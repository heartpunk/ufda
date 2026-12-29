import Reference.NativeCar
import FirstFutamura
import Ayxg.QfAbv.JsonCodec
import Ayxg.QfAbv.FpEval

open Ayxg.QfAbv Ayxg.QfAbv.JsonCodec Ayxg.Storage

private local instance : FPInterpretation where
  nanBits := fun _ x _ => x.rawBits
  nanBits_isNaN := by
    intro f x h
    rw [FPValue.rawBits_roundtrip]
    exact h
  invalidToBV := fun _ _ _ _ _ => 0
  zeroTie := fun _ _ leftNegative => leftNegative

def ctx : Ctx :=
  [⟨"guest_register", .bv 64⟩, ⟨"qemu_env", .bv 64⟩, ⟨"qemu_memory", .array 64 8⟩]

def compareRegister (offset bytes : Nat) : Expr ctx .bool :=
  let guest : Expr ctx (.bv 64) := .var .here
  let base : Expr ctx (.bv 64) := .var (.there .here)
  let mem : Expr ctx (.array 64 8) := .var (.there (.there .here))
  let load := (List.range bytes).foldl (fun acc i =>
    let addr := Expr.bvBin .add 64 base (.bvLit 64 (offset + i))
    let byte := Expr.zeroExt 8 56 (.select 64 8 mem addr)
    .bvBin .or 64 acc (.bvBin .shl 64 byte (.bvLit 64 (8 * i)))) (.bvLit 64 0)
  .eqBv 64 guest load

def sample (guest base offset bytes host : Nat) : Env ctx :=
  let start := BitVec.ofNat 64 (base + offset)
  let ram : Mem 64 8 := Mem.ofFn fun a =>
    let i := (a - start).toNat
    if i < bytes then BitVec.ofNat 8 (host >>> (i * 8)) else 0
  .cons (BitVec.ofNat 64 guest) (.cons (BitVec.ofNat 64 base) (.cons ram .nil))

def check (run : Env ctx → Bool) (id : String) (base offset bytes guest host : Nat) : IO Unit := do
  unless Eval.eval (sample guest base offset bytes host) (compareRegister offset bytes) == run (sample guest base offset bytes host) do
    throw (IO.userError s!"{id}: expression changed on serialization")
  let alternate := host ^^^ 1
  let at' (g b h : Nat) := run (sample g b offset bytes h)
  unless at' guest base host && !at' (guest ^^^ 1) base host &&
      !at' guest base alternate && at' alternate base alternate &&
      at' guest (base + 0x100000) host do
    throw (IO.userError s!"{id}: comparison failed a positive or negative control")
  IO.println s!"{id}: agreement, wrong guest, wrong host, changed pair, relocated env PASS"

def main : List String → IO UInt32
  | [receipts, output] => do
    let lines := (← IO.FS.readFile receipts).splitOn "\n" |>.filter (!·.isEmpty)
    unless lines.length == 12 do throw (IO.userError "expected twelve fixture cases")
    let mut roots : Array (String × Nat × Nat) := #[]
    let mut observations : Array (String × String × Nat × Nat × Nat) := #[]
    for row in lines do
      let [id, reg, b, o, w, g, h] := row.splitOn "\t" | throw (IO.userError s!"bad row: {row}")
      let [some base, some offset, some bytes, some guest, some host] :=
        [b,o,w,g,h].map String.toNat? | throw (IO.userError s!"bad receipt: {row}")
      unless bytes > 0 && bytes ≤ 8 do throw (IO.userError s!"bad field width: {bytes}")
      match roots.find? (fun (r, _, _) => r == reg) with
      | some (_, priorOffset, priorBytes) =>
        unless offset == priorOffset && bytes == priorBytes do
          throw (IO.userError s!"{id}: layout differs across snapshots")
      | none => roots := roots.push (reg, offset, bytes)
      observations := observations.push (id, reg, base, guest, host)
    unless roots.size == 3 do throw (IO.userError "expected three distinct registers")
    let typed := roots.toList.map fun (_, offset, bytes) => TypedExpr.mk .bool (compareRegister offset bytes)
    let n (x : Nat) := Car.Value.int (.ofNat x)
    let payload := Car.Value.map #[
      ("schema", .text "ufda-fsoa-qemu-register-equality-v1"),
      ("declarations", .array (ctx.toArray.map fun d =>
        .map #[("name", .text d.name), ("sort", .text (if d.name == "qemu_memory" then "array[bv64,bv8]" else "bv64"))])),
      ("registers", .array ((roots.zipIdx).map fun ((name, offset, bytes), i) =>
        .map #[("name", .text name), ("offset", n offset), ("bytes", n bytes), ("relation", .map #[("$expr", n i)])]))]
    let artifact ← IO.ofExcept (CborArtifact.Artifact.ofRoots typed payload)
    let data ← artifact.encode
    let decoded ← IO.ofExcept (CborArtifact.unpack (← Car.decodeDagCbor data))
    let decoded ← IO.ofExcept (decoded.readRoots ctx)
    let decoded ← IO.ofExcept (decoded.mapM (asSort .bool))
    for (id, reg, base, guest, host) in observations do
      let some ((_, offset, bytes), i) := roots.zipIdx.find? (fun ((r,_,_),_) => r == reg)
        | throw (IO.userError s!"{id}: missing root")
      let some relation := decoded[i]? | throw (IO.userError s!"{id}: lost decoded root")
      check (fun env => Eval.eval env relation) id base offset bytes guest host
    let cid ← Car.dagCborCid data
    Car.writeFile output #[cid] (fun emit => emit cid data)
    return 0
  | _ => throw (IO.userError "usage: FsoaRegisterMappings RECEIPTS OUTPUT.car")
