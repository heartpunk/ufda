module

public import Reference.NativeCar
public import FirstFutamura
public import Ayxg.QfAbv.FpEval
import Lean.Data.Json.Parser

public section

namespace QemuGdbDirect
open Lean Ayxg.QfAbv Ayxg.QfAbv.JsonCodec Ayxg.LTS.QfAbv Ayxg.Storage
open Futamura.Sketch

local instance : FPInterpretation where
  nanBits := fun _ x _ => x.rawBits
  nanBits_isNaN := by
    intro f x h
    rw [FPValue.rawBits_roundtrip]
    exact h
  invalidToBV := fun _ _ _ _ _ => 0
  zeroTie := fun _ _ leftNegative => leftNegative

/-- Native GDB 17.2 image addresses in the WRUH model's load coordinates. -/
def parsePC : Nat := 0x10269a0
def evalPC : Nat := 0xe73370
def logicalNotPC : Nat := 0x1282870
def contentsPC : Nat := 0x129dcc0
-- Reserved synthetic return addresses outside the extracted executable.
def parsedPC : Nat := 0x7fff000000000100
def evaluatedPC : Nat := 0x7fff000000000200
def donePC : Nat := 0x7fff000000000300

abbrev Word (Γ : Ctx) := Expr Γ (.bv 64)
abbrev RAM (Γ : Ctx) := Expr Γ (.array 64 8)
private def lit (n : Nat) : Word Γ := .bvLit 64 n
private def add (p : Word Γ) (n : Nat) : Word Γ := .bvBin .add 64 p (lit n)
private def sub (p : Word Γ) (n : Nat) : Word Γ := .bvBin .sub 64 p (lit n)
private def word (x : Word Γ) : TypedExpr Γ := .mk _ x
private def atPC (rip : Word Γ) (pc : Nat) : Expr Γ .bool := .eqBv 64 rip (lit pc)

private def readWord (mem : RAM Γ) (address : Word Γ) : Word Γ :=
  (List.range 8).foldl (fun acc i => .bvBin .or 64 acc
    (.bvBin .shl 64 (.zeroExt 8 56 (.select 64 8 mem (add address i))) (lit (8*i)))) (lit 0)

private def writeWord (mem : RAM Γ) (address value : Word Γ) : RAM Γ :=
  (List.range 8).foldl (fun acc i => .store 64 8 acc (add address i)
    (.extract ⟨7, 0, by decide, by decide⟩ (.bvBin .lshr 64 value (lit (8*i))))) mem

private def slot (Γ : Ctx) (name : String) : Except String (Word Γ) := do
  asSort (.bv 64) (← lookup name Γ)

private def assignments (Γ : Ctx) (updates : List (String × TypedExpr Γ)) :
    (out : Ctx) → Except String (StateUpdate Γ out)
  | [] => pure .nil
  | d :: rest => do
    let value ← match updates.lookup d.name with
      | some v => pure v
      | none => lookup d.name Γ
    return .cons (← asSort d.sort value) (← assignments Γ updates rest)

structure Input where
  id : String
  text : String
  condition : Bool
  scopePC : Option Nat

structure Wiring (Γ : Ctx) where
  entry : StateUpdate Γ Γ
  parseReturn : SymbolicLabel Γ
  evalReturn : SymbolicLabel Γ
  returned : Expr Γ .bool
  stop : Option (Expr Γ .bool)
  bytes : Option (Word Γ × Word Γ)

/-- The input is initialized GDB state at the agreed runtime boundary. Its
    RSP is the argument-frame stack pointer (mod 16 = 8), with writable caller
    scratch from RSP to RSP+24+expression length; RCX is the lexical block,
    and RDX is the frame PC for expressions with no fixed breakpoint PC.
    The QEMU memory/register/convenience bindings in that state stay dynamic. -/
def wire (Γ : Ctx) (input : Input) : Except String (Wiring Γ) := do
  let [memory] := Γ.filter (fun d => d.sort == .array 64 8)
    | throw "expected the GDB byte-memory slot"
  let mem ← asSort (.array 64 8) (← lookup memory.name Γ)
  let rip ← slot Γ "rip"
  let rsp ← slot Γ "rsp"
  let rax ← slot Γ "rax"
  let rdx ← slot Γ "rdx"
  let textAddr := add rsp 24
  let str := input.text.toUTF8.data.push 0
  let withText := (List.range str.size).foldl (fun v i =>
    .store 64 8 v (add textAddr i) (.bvLit 8 ((str[i]?.getD 0).toNat))) mem
  -- SysV sret: RDI = &expression_up; RSI = &cursor; RDX = PC;
  -- RCX = block; R8 = flags; R9 = tracker. Leave native block in RCX.
  let parsedMem := writeWord (writeWord withText (add rsp 16) textAddr) rsp (lit parsedPC)
  let entry ← assignments Γ
    [(memory.name, .mk _ parsedMem), ("rip", word (lit parsePC)),
     ("rdi", word (add rsp 8)), ("rsi", word (add rsp 16)),
     ("rdx", word (input.scopePC.map lit |>.getD rdx)),
     ("r8", word (lit 0)), ("r9", word (lit 0))] Γ
  -- A native ret advanced RSP by eight. The sret payload is at that RSP,
  -- exactly as GDB's caller loads the unique_ptr after parse_exp_1.
  let afterParse ← assignments Γ
    [(memory.name, .mk _ (writeWord mem (sub rsp 8) (lit evaluatedPC))),
     ("rsp", word (sub rsp 8)), ("rip", word (lit evalPC)),
     ("rdi", word (readWord mem rsp)), ("rsi", word (lit 0)),
     ("rdx", word (lit 0))] Γ
  -- Eval returns value*. Use the native result operation, not pointer truthiness
  -- or CLI printing. contents() returns array_view {data, size} in RAX:RDX.
  let outPC := if input.condition then logicalNotPC else contentsPC
  let afterEval ← assignments Γ
    [(memory.name, .mk _ (writeWord mem (sub rsp 8) (lit donePC))),
     ("rsp", word (sub rsp 8)), ("rip", word (lit outPC)), ("rdi", word rax)] Γ
  return ⟨entry, ⟨atPC rip parsedPC, afterParse⟩, ⟨atPC rip evaluatedPC, afterEval⟩,
    atPC rip donePC, (if input.condition then some (.eqBv 64 (.bvBin .and 64 rax (lit 1)) (lit 0)) else none),
    (if input.condition then none else some (rax, rdx))⟩

/-- The residual reuses the source edges and adds only the two ABI handoffs. -/
def source (w : Wiring Γ) (gdb : System Γ (SymbolicLabel Γ)) : System Γ (SymbolicLabel Γ) :=
  { transAt := fun _ =>
      let labels := (gdb.transAt ()).map gdb.edgeSemantics.symbolicLabel
      letI := labels.inst
      Ayxg.Enumeration.ofIter ([w.parseReturn, w.evalReturn].iter.append labels.iter)
    edgeSemantics := { source := fun _ => (), symbolicLabel := id, nextControl := fun _ _ => () } }

/-- Bind an expression through UTEM's existing Project interface. No discovery. -/
def project : Project (StateUpdate Γ Γ) (SymbolicLabel Γ) (SymbolicLabel Γ) Γ Γ Γ :=
  fun boundEntry wiredSource => ⟨wiredSource, boundEntry⟩

/-- Compose the native graph with the two ABI transitions before binding code
    with the existing UTEM interface. Its runtime input is still an AYXG Env. -/
def residual (w : Wiring Γ) (gdb : System Γ (SymbolicLabel Γ)) :=
  project w.entry (source w gdb)

inductive Result where
  | stop (value : Bool)
  | bytes (address count : BitVec 64) (memory : Mem 64 8)

/-- Observe the actual result only at the synthetic return. A byte result is
    the complete native slice; it is not coerced to one machine word. -/
def result (w : Wiring Γ) (env : Env Γ) : Except String (Option Result) := do
  unless Eval.eval env w.returned do return none
  match w.stop, w.bytes with
  | some stop, _ => return some (.stop (Eval.eval env stop))
  | _, some (addr, count) =>
      let [memory] := Γ.filter (fun d => d.sort == .array 64 8)
        | throw "expected the GDB byte-memory slot"
      let ram ← asSort (.array 64 8) (← lookup memory.name Γ)
      return some (.bytes (Eval.eval env addr) (Eval.eval env count) (Eval.eval env ram))
  | _, _ => throw "missing GDB result expression"

private def blank : (s : TermSort) → Denote s
  | .bool => false
  | .bv _ => 0
  | .array _ _ => Mem.ofFn fun _ => 0
  | .roundingMode => .rne
  | .fp f => FPValue.ofBits f 0

private def blankEnv : (Γ : Ctx) → Env Γ
  | [] => .nil
  | d :: ds => .cons (blank d.sort) (blankEnv ds)

/-- Check the typed ABI handoffs independently of the implementation of native
    parse/eval, using register and memory values at each call boundary. -/
def checkHandoffs (Γ : Ctx) (c : Input) : Except String Unit := do
  let w ← wire Γ c
  let [memory] := Γ.filter (fun d => d.sort == .array 64 8)
    | throw "expected one memory slot"
  let ram ← asSort (.array 64 8) (← lookup memory.name Γ)
  let rip ← slot Γ "rip"
  let rsp ← slot Γ "rsp"
  let rdi ← slot Γ "rdi"
  let rsi ← slot Γ "rsi"
  let rdx ← slot Γ "rdx"
  let rcx ← slot Γ "rcx"
  let a := 0x8008
  let init ← assignments Γ [("rsp", word (lit a)), ("rdx", word (lit 0x403000)),
    ("rcx", word (lit 0x4000))] Γ
  let s := w.entry.eval (init.eval (blankEnv Γ))
  let get (x : Word Γ) (env : Env Γ) := (Eval.eval env x).toNat
  unless get rip s == parsePC && get rsp s == a && get rdi s == a+8 && get rsi s == a+16 &&
    get rdx s == c.scopePC.getD 0x403000 && get rcx s == 0x4000 &&
    get (readWord ram (lit a)) s == parsedPC && get (readWord ram (lit (a+16))) s == a+24 do
    throw s!"{c.id}: bad parse input frame"
  let text := c.text.toUTF8.data.push 0
  let nativeMem := Eval.eval s ram
  unless (List.range text.size).all (fun i =>
    (nativeMem (BitVec.ofNat 64 (a+24+i))).toNat == (text[i]?.getD 0).toNat) do
    throw s!"{c.id}: fixed text did not reach parse input"
  let parsed ← assignments Γ [("rip", word (lit parsedPC)), ("rsp", word (lit (a+8))),
    (memory.name, .mk _ (writeWord ram (lit (a+8)) (lit 0x400040)))] Γ
  let s := parsed.eval s
  unless Eval.eval s w.parseReturn.guard do throw "parse handoff disabled"
  let s := w.parseReturn.update.eval s
  unless get rip s == evalPC && get rsp s == a && get rdi s == 0x400040 &&
    get rsi s == 0 && get rdx s == 0 && get (readWord ram (lit a)) s == evaluatedPC do
    throw s!"{c.id}: parse result did not become eval input"
  let evaluated ← assignments Γ [("rip", word (lit evaluatedPC)), ("rsp", word (lit (a+8))),
    ("rax", word (lit 0x404040))] Γ
  let s := evaluated.eval s
  unless Eval.eval s w.evalReturn.guard do throw "eval handoff disabled"
  let s := w.evalReturn.update.eval s
  unless get rip s == (if c.condition then logicalNotPC else contentsPC) &&
    get rdi s == 0x404040 && get (readWord ram (lit a)) s == donePC do
    throw s!"{c.id}: eval value did not reach the result operation"
  let finish (value : Nat) := assignments Γ [("rip", word (lit donePC)),
    ("rax", word (lit value)), ("rdx", word (lit 80)),
    (memory.name, .mk _ (.store 64 8 ram (lit 0x7000) (.bvLit 8 0x5a)))] Γ
  if c.condition then
    let some (.stop true) ← result w ((← finish 0).eval s) | throw "wrong true result"
    let some (.stop false) ← result w ((← finish 1).eval s) | throw "wrong false result"
  else
    let some (.bytes addr count m) ← result w ((← finish 0x7000).eval s) | throw "wrong byte result"
    unless addr.toNat == 0x7000 && count.toNat == 80 && (m addr).toNat == 0x5a do
      throw "byte result did not preserve address, length, and contents"

private def n (x : Nat) : Car.Value := .int (.ofNat x)
private def ref (i : Nat) : Car.Value := .map #[("$expr", n i)]
private def rootsOf : StateUpdate Γ Δ → List (TypedExpr Γ)
  | .nil => []
  | .cons x xs => .mk _ x :: rootsOf xs

private partial def metadata : Json → Except String Car.Value
  | .null => pure .null
  | .bool x => pure (.bool x)
  | .str x => pure (.text x)
  | .num x => return .int (← (Json.num x).getInt?)
  | .arr a => return .array (← a.mapM metadata)
  | .obj a => return .map (← a.toList.toArray.mapM fun (k, v) => do pure (k, ← metadata v))

/-- Serialize typed entry/bridge/result syntax with a link to the shared CAR graph. -/
def encodeExpression (Γ : Ctx) (input : Input) : IO (ByteArray × ByteArray) := do
  let w ← IO.ofExcept (wire Γ input)
  let entry := rootsOf w.entry
  let parseUpdate := rootsOf w.parseReturn.update
  let evalUpdate := rootsOf w.evalReturn.update
  let p := entry.length
  let e := p + 1 + parseUpdate.length
  let r := e + 1 + evalUpdate.length
  let refs (start len : Nat) := Car.Value.array ((List.range len).toArray.map fun i => ref (start+i))
  let resultRoots := match w.stop, w.bytes with
    | some stop, _ => [TypedExpr.mk .bool stop]
    | _, some (address, size) => [word address, word size]
    | _, _ => []
  let result := if input.condition then Car.Value.map #[("stop", ref (r+1))]
    else .map #[("address", ref (r+1)), ("size", ref (r+2)), ("memory", .text "gdb")]
  let ds ← IO.ofExcept (Γ.toArray.mapM fun d => metadata (Json.mkObj [("name", .str d.name), ("sort", sortJson d.sort)]))
  let payload := Car.Value.map #[
    ("schema", .text "ufda-gdb-direct-ayxg-v1"),
    ("id", .text input.id), ("expression", .text input.text), ("declarations", .array ds),
    ("entry", refs 0 p), ("bridges", .array #[
      .map #[("guard", ref p), ("update", refs (p+1) parseUpdate.length)],
      .map #[("guard", ref e), ("update", refs (e+1) evalUpdate.length)]]),
    ("returned", ref r), ("result", result)]
  let roots := entry ++ [TypedExpr.mk .bool w.parseReturn.guard] ++ parseUpdate ++
    [TypedExpr.mk .bool w.evalReturn.guard] ++ evalUpdate ++ [TypedExpr.mk .bool w.returned] ++ resultRoots
  let artifact ← IO.ofExcept (CborArtifact.Artifact.ofRoots roots payload)
  let bytes ← artifact.encode
  let decoded ← IO.ofExcept (CborArtifact.unpack (← Car.decodeDagCbor bytes))
  let checked ← IO.ofExcept (decoded.readRoots Γ)
  unless checked.length == roots.length do throw (IO.userError "AYXG round-trip lost expression roots")
  return (← Car.dagCborCid bytes, bytes)

end QemuGdbDirect

namespace QemuGdbDirect
open Lean Ayxg.QfAbv Ayxg.QfAbv.JsonCodec Ayxg.Storage
open Futamura.Reference

private def selection (action : String) : Except String (String × String) :=
  match action with
  | "load-breakpoints" => pure ("load", "condition")
  | "load-reads" => pure ("load", "read")
  | "step-breakpoints" => pure ("step", "condition")
  | "step-reads" => pure ("step", "read")
  | _ => throw s!"unknown action: {action}"

private def inputs (action : String) (receipts : System.FilePath) : IO (Array Input) := do
  let (mode, kind) ← IO.ofExcept (selection action)
  let dir := receipts / s!"{mode}-final"
  let manifest ← IO.ofExcept (Json.parse (← IO.FS.readFile (dir / "projection-inputs.json")))
  let native ← IO.ofExcept (Json.parse (← IO.FS.readFile (dir / "gdb-scoped-arguments.json")))
  let rows ← IO.ofExcept ((field manifest "expressions").bind Json.getArr?)
  IO.ofExcept <| (rows.toList.filterMapM fun j => do
    let observedKind ← (← field j "kind").getStr?
    if observedKind != kind then return none
    let id ← (← field j "id").getStr?
    let text ← (← field j "rendered").getStr?
    let scopePC ← if kind == "condition" then
      some <$> ((field native id).bind fun x => (field x "scope_pc").bind Json.getNat?)
      else pure none
    unless !text.isEmpty && !text.contains (Char.ofNat 0) do throw s!"invalid fixed expression {id}"
    return some (Input.mk id text (kind == "condition") scopePC)).map List.toArray

/-- Read the authenticated CAR graph root and check the actual GDB entry sites.
    Decode only those containing shards; the residual links the full shared graph. -/
private def readBase (action : String) (path : System.FilePath) : IO (ByteArray × Ctx) := do
  let (_, kind) ← IO.ofExcept (selection action)
  let sites := [parsePC, evalPC, if kind == "condition" then logicalNotPC else contentsPC]
  let roots ← Car.foldFile path.toString (#[] : Array ByteArray)
    (fun s r => pure (s.push r)) (fun s _ _ => pure s)
  let #[root] := roots | throw (IO.userError "expected one GDB graph root")
  let (decls, missing) ← NativeCar.foldSelected path
    (fun r => sites.any fun pc => r.start ≤ pc - 0x400000 && pc - 0x400000 < r.stop)
    ((none : Option Ctx), sites) (fun (ctx, missing) _ shard => do
      if let some previous := ctx then
        unless previous == shard.context do throw (IO.userError "GDB declaration mismatch")
      let remain := missing.filter fun pc => !shard.edges.any (fun e => e.source == pc)
      return (some shard.context, remain))
  unless missing.isEmpty do throw (IO.userError s!"GDB entry site not modeled: {missing}")
  let some ctx := decls | throw (IO.userError "empty GDB graph")
  return (root, ctx)

def run (action : String) (receipts archive output : System.FilePath) : IO UInt32 := do
  let cases ← inputs action receipts
  unless !cases.isEmpty do throw (IO.userError s!"empty action {action}")
  let (base, ctx) ← readBase action archive
  let blocks ← cases.mapM fun c => do
    IO.ofExcept (checkHandoffs ctx c)
    let (cid, data) ← encodeExpression ctx c
    return (c.id, cid, data)
  let root ← Car.encodeDagCbor (.map #[("schema", .text "ufda-gdb-direct-ayxg-bundle-v1"),
    ("action", .text action), ("graph", .link base),
    ("expressions", .array (blocks.map fun (id,cid,_) => .map #[("id", .text id), ("model", .link cid)]))])
  let cid ← Car.dagCborCid root
  Car.writeFile output #[cid] fun emit => do
    emit cid root
    for (_, c, block) in blocks do emit c block
  IO.println s!"{action}: wrote {cases.size} direct AYXG residuals referencing the shared GDB graph"
  return 0

end QemuGdbDirect

def main : List String → IO UInt32
  | [action, receipts, archive, output] => QemuGdbDirect.run action receipts archive output
  | _ => throw (IO.userError "usage: gdb-direct-projection ACTION RECEIPTS GDB_CAR OUTPUT")
