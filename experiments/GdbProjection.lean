module

public import Reference.NativeCar
public import Reference.Projector
public import Ayxg.QfAbv.FpEval
import Lean.Data.Json.Parser

public section

open Lean Ayxg.QfAbv Ayxg.QfAbv.JsonCodec Ayxg.LTS.QfAbv
open Futamura.Reference

namespace QemuGdbProjection

-- The existing executable choices from AYXG's legacy ExecutableFP module.
local instance : FPInterpretation where
  nanBits := fun _ x _ => x.rawBits
  nanBits_isNaN := by
    intro f x h
    rw [FPValue.rawBits_roundtrip]
    exact h
  invalidToBV := fun _ _ _ _ _ => 0
  zeroTie := fun _ _ leftNegative => leftNegative

structure Action where
  name : String
  manifest : System.FilePath
  kind : String
  entry : Nat

def action (name : String) (ds : System.FilePath) : Except String Action :=
  match name with
  | "load-breakpoints" => pure ⟨name, ds / "load-final/projection-inputs.json", "condition", 0xcfd9c0⟩
  | "load-reads" => pure ⟨name, ds / "load-final/projection-inputs.json", "read", 0x104e350⟩
  | "step-breakpoints" => pure ⟨name, ds / "step-final/projection-inputs.json", "condition", 0xcfd9c0⟩
  | "step-reads" => pure ⟨name, ds / "step-final/projection-inputs.json", "read", 0x104e350⟩
  | _ => throw s!"unknown QEMU GDB projection action: {name}"

structure Model where
  image : String
  ctx : Ctx
  edges : List (NativeShard.Edge ctx)
  gaps : Nat

def addShard (acc : Option Model) (shard : NativeShard.Shard) : IO (Option Model) := do
  match acc with
  | none => return some ⟨shard.image, shard.context, shard.edges.toList, shard.unmodeled.size⟩
  | some old =>
    if h : shard.context = old.ctx then
      unless old.image == shard.image do throw (IO.userError "mixed GDB images")
      let edges : Array (NativeShard.Edge old.ctx) := h ▸ shard.edges
      return some {old with edges := edges.toList ++ old.edges,
                            gaps := old.gaps + shard.unmodeled.size}
    else throw (IO.userError "inconsistent declaration contexts in GDB archive")

def update (Γ : Ctx) (assignments : List (String × TypedExpr Γ)) :
    (out : Ctx) → Except String (StateUpdate Γ out)
  | [] => pure .nil
  | d :: ds => do
    let rhs ← match assignments.lookup d.name with
      | some t => pure t
      | none => lookup d.name Γ
    return .cons (← asSort d.sort rhs) (← update Γ assignments ds)

def lookupVar (Γ : Ctx) (name : String) (sort : TermSort) : Except String (Var Γ sort) := do
  let .var v ← asSort sort (← lookup name Γ) | throw s!"expected variable {name}"
  return v

def guardedEdges (m : Model) : Except String (List
    (NativeShard.Edge m.ctx × SymbolicLabel m.ctx)) := do
  let pc := Expr.var (← lookupVar m.ctx "rip" (.bv 64))
  for e in m.edges do
    let raw ← field e.original "summary"
    if (field raw "external_effect").isOk then
      throw s!"GDB external effect at {e.site}:{e.outcome} needs its actual boundary semantics"
  return (← NativeShard.indexedEdges m.edges pc).map (·.edge)

def system (m : Model) (edges : List (NativeShard.Edge m.ctx × SymbolicLabel m.ctx)) :
    Futamura.Sketch.System m.ctx (NativeShard.Edge m.ctx × SymbolicLabel m.ctx) :=
  { transAt := fun _ => Ayxg.Enumeration.ofList edges, edgeSemantics := {
    source := fun _ => (), symbolicLabel := Prod.snd, nextControl := fun _ _ => () }}

/-- The input carries initialized debugger state. The experiment only overwrites
    the evaluator's instruction pointer, its text pointer, and the exact C
    string bytes in its caller-supplied input buffer. -/
def bindText (Γ : Ctx) (entry buffer : Nat) (scope : Option Nat) (s : String) :
    Except String (StateUpdate Γ Γ × Tracked Γ) := do
  let memFields := Γ.filter (fun d => d.sort == .array 64 8)
  let [mem] := memFields | throw "expected one GDB byte memory declaration"
  let memVar ← lookupVar Γ mem.name (.array 64 8)
  let rip ← lookupVar Γ "rip" (.bv 64)
  let rdi ← lookupVar Γ "rdi" (.bv 64)
  let rsi ← lookupVar Γ "rsi" (.bv 64)
  -- SysV RSI is the location argument to the real condition installer.
  -- The native GDB 17.2 DWARF gives bp_location::address at offset 104.
  let initial : Expr Γ (.array 64 8) := match scope with
    | none => .var memVar
    | some pc =>
      (List.range 8).foldl (fun v i => .store 64 8 v
        (.bvBin .add 64 (.var rsi) (.bvLit 64 (104 + i)))
        (.bvLit 8 (pc / (256 ^ i) % 256))) (.var memVar)
  let data := s.toUTF8.data.push 0
  let bits : Expr Γ (.array 64 8) := (List.range data.size).foldl
    (fun v i => .store 64 8 v (.bvLit 64 (buffer + i)) (.bvLit 8 ((data[i]?.getD 0).toNat)))
    initial
  let seed ← update Γ [(mem.name, .mk _ bits),
                        ("rip", .mk _ (.bvLit 64 entry)), ("rdi", .mk _ (.bvLit 64 buffer))] Γ
  let tracked : Tracked Γ := [⟨_, .variable rip⟩, ⟨_, .variable rdi⟩] ++
    ((List.range data.size).map (fun i => ⟨_, .memory memVar (BitVec.ofNat 64 (buffer + i))⟩))
  return (seed, tracked)

open Ayxg.Storage

private def updateRoots : StateUpdate Γ Δ → List (TypedExpr Γ)
  | .nil => []
  | .cons rhs rest => .mk _ rhs :: updateRoots rest

private def indices (first count : Nat) : Car.Value :=
  .array ((List.range count).toArray.map fun i => .map #[("$expr", .int (.ofNat (first + i)))])

private partial def metadataValue : Json → Except String Car.Value
  | .null => pure .null
  | .bool b => pure (.bool b)
  | .str s => pure (.text s)
  | .num n => return .int (← (Json.num n).getInt?)
  | .arr a => return .array (← a.mapM metadataValue)
  | .obj a => do
    return .map (← a.toList.toArray.mapM fun (k,v) => do pure (k, ← metadataValue v))

def compiled (m : Model)
    (source : Futamura.Sketch.System m.ctx (NativeShard.Edge m.ctx × SymbolicLabel m.ctx))
    (id : String) (entry buffer : Nat) (scope : Option Nat) (text : String) :
    Except String CborArtifact.Artifact := do
  let (init, cells) ← bindText m.ctx entry buffer scope text
  let residual := Futamura.Reference.project 15000 cells (fun (_ : Unit) => init) () source
  let decls : Ctx := ResidualCtx 15000 m.ctx
  let entryRoots := updateRoots residual.entry
  -- The input and residual contexts differ by UTEM's executable context tag.
  let graphRootsAndInfo := (residual.system.transAt ()).toList.foldl
    (fun (acc : List (TypedExpr decls) × Array Car.Value × Nat) edge =>
      let payload := edge.label
      let edgeRoots := TypedExpr.mk .bool payload.guard :: updateRoots payload.update
      let record : Car.Value := .map #[
        ("site", .int (.ofNat edge.origin.1.site)),
        ("outcome", .int (.ofNat edge.origin.1.outcome)),
        ("sourceContext", .int (.ofNat edge.sourceContext.val)),
        ("targetContext", .int (.ofNat edge.targetContext.val)),
        ("guard", .map #[("$expr", .int (.ofNat acc.2.2))]),
        ("update", indices (acc.2.2 + 1) (updateRoots payload.update).length)]
      (edgeRoots.reverse ++ acc.1, acc.2.1.push record, acc.2.2 + edgeRoots.length))
    ([], #[], 0)
  let declarations ← decls.toArray.mapM fun d => do
    pure (Car.Value.map #[("name", .text d.name), ("sort", ← metadataValue (sortJson d.sort))])
  -- Entry roots are in the pre-tag context and are serialized separately using
  -- AYXG's typed expression DAG codec, not merged with graph-root indices.
  let entryData ← metadataValue (writeRootsDag entryRoots)
  let doc : Car.Value := .map #[
    ("schema", .text "ufda-utem-residual-v1"),
    ("expression_id", .text id),
    ("source_image_sha256", .text m.image),
    ("source_unmodeled_sites", .int (.ofNat m.gaps)),
    ("declarations", .array declarations),
    ("entry", entryData),
    ("edges", .array graphRootsAndInfo.2.1)]
  CborArtifact.Artifact.ofRoots graphRootsAndInfo.1.reverse doc

def run (a : Action) (archive : System.FilePath) (out : System.FilePath) : IO UInt32 := do
  let manifest ← IO.ofExcept (Json.parse (← IO.FS.readFile a.manifest))
  let rows ← IO.ofExcept ((field manifest "expressions").bind Json.getArr?)
  let expressions ← IO.ofExcept <| rows.toList.filterMapM fun j => do
    if (← (← field j "kind").getStr?) == a.kind then
      return some (← (← field j "id").getStr?, ← (← field j "rendered").getStr?)
    else return none
  if expressions.isEmpty then throw (IO.userError s!"empty validated {a.name} input")
  IO.eprintln s!"{a.name}: {expressions.length} validated expression(s)"
  let entryFile := a.manifest.parent.getD "." / "gdb-scoped-arguments.json"
  let hasEntry ← entryFile.pathExists
  let evaluatorOffset := a.entry - 0x400000
  let some model ← NativeCar.foldSelected archive
      (fun r => hasEntry || (r.start ≤ evaluatorOffset && evaluatorOffset < r.stop)) none
      (fun acc _ shard => addShard acc shard)
    | throw (IO.userError "empty GDB archive")
  unless model.edges.any (fun e => e.source == a.entry) do
    throw (IO.userError s!"GDB evaluator entry {a.entry} is absent")
  if model.gaps != 0 then
    IO.eprintln s!"{model.gaps} sites are explicitly unmodeled in the source archive"
  -- A concrete buffer address is deliberately not guessed. The session
  -- adapter has to reserve it, supply valid initialized GDB language/frame
  -- context, and provide the observation for value or stop/continue.
  unless hasEntry do
    throw (IO.userError s!"{a.name}: no native GDB entry binding at {entryFile}")
  let entryState ← IO.ofExcept (Json.parse (← IO.FS.readFile entryFile))
  -- Write actual typed residual blocks, not just a count of transitions.
  IO.eprintln s!"{a.name}: decoded {model.edges.length} GDB edges"
  let sourceSystem := system model (← IO.ofExcept (guardedEdges model))
  let models ← expressions.mapM fun (id, source) => do
    let args ← IO.ofExcept (field entryState id)
    let entry ← IO.ofExcept (natField args "model_entry")
    unless entry == a.entry do throw (IO.userError s!"entry mismatch for {id}")
    let buffer ← IO.ofExcept (natField args "text_buffer")
    let scope ← if a.kind == "condition" then some <$> IO.ofExcept (natField args "scope_pc")
      else pure none
    let argument ← IO.ofExcept ((field args "text").bind Json.getStr?)
    unless !source.isEmpty && !argument.isEmpty do throw (IO.userError s!"empty GDB argument for {id}")
    IO.eprintln s!"{a.name}: calling UTEM for {id}"
    let artifact ← IO.ofExcept (compiled model sourceSystem id entry buffer scope argument)
    let block ← artifact.encode
    let cid ← Car.dagCborCid block
    return (id, cid, block)
  let root ← Car.encodeDagCbor (.map #[
    ("schema", .text "ufda-utem-residual-car-v1"),
    ("action", .text a.name),
    ("models", .array (models.toArray.map fun (id,cid,_) =>
        .map #[("id", .text id), ("model", .link cid)]))])
  let cid ← Ayxg.Storage.Car.dagCborCid root
  Ayxg.Storage.Car.writeFile out #[cid] fun emit => do
    emit cid root
    for (_, cid, block) in models do emit cid block
  return 0

end QemuGdbProjection

def main : List String → IO UInt32
  | [kind, receipts, archive, out] => do
    let a ← IO.ofExcept (QemuGdbProjection.action kind (System.FilePath.mk receipts))
    QemuGdbProjection.run a (System.FilePath.mk archive) (System.FilePath.mk out)
  | _ => throw (IO.userError "usage: gdb-projection ACTION RECEIPTS_DIR GDB_CAR OUTPUT")
