import Reference.NativeCar
import Ayxg.QfAbv.Eval
import Ayxg.QfAbv.JsonCodec
import Ayxg.QfAbv.FpEval

namespace QemuFsoaFixture
open Ayxg.QfAbv Ayxg.QfAbv.JsonCodec Ayxg.Storage

private local instance : FPInterpretation where
  nanBits := fun _ x _ => x.rawBits
  nanBits_isNaN := by intro f x h; rw [FPValue.rawBits_roundtrip]; exact h
  invalidToBV := fun _ _ _ _ _ => 0
  zeroTie := fun _ _ leftNegative => leftNegative

def ctx : Ctx :=
  [⟨"guest_register", .bv 64⟩, ⟨"qemu_env", .bv 64⟩, ⟨"qemu_memory", .array 64 8⟩]

structure Guest where
  rax : BitVec 64
  rsp : BitVec 64
  cs : BitVec 64

structure Host where
  base : BitVec 64
  mem : BitVec 64 → BitVec 8

abbrev View := Guest → Host → Bool

structure Cut where
  selector : String
  view : View

structure Problem where
  entry : Cut
  exit : Cut

def loadProblem (view : View) : Problem :=
  ⟨⟨"load.elf-entry", view⟩, ⟨"load.guest-exit", view⟩⟩

def stepProblem (view : View) : Problem :=
  ⟨⟨"step.guest-entry", view⟩, ⟨"step.guest-matching-exit", view⟩⟩

/-- For each admitted host representative, compare the candidate's outcomes
    exactly with that representative's first matching exits. Do not union
    results from host states that share the same entry view. -/
def Problem.correct (p : Problem) {State : Type} (observe : State → Host)
    (admitted : String → State → Prop)
    (firstMatchingExit : String → String → State → State → Prop)
    (candidate : Guest → Guest → Prop) : Prop :=
  (∀ g₀ g₁, candidate g₀ g₁ → ∃ s, admitted p.entry.selector s ∧
    p.entry.view g₀ (observe s) = true) ∧
  (∀ s g₀, admitted p.entry.selector s → p.entry.view g₀ (observe s) = true →
    ∀ g₁, candidate g₀ g₁ ↔ ∃ s',
      firstMatchingExit p.entry.selector p.exit.selector s s' ∧
      p.exit.view g₁ (observe s') = true)

def loadView (path : String) : IO View := do
  let (roots, blocks) ← Car.foldFile path ((#[] : Array ByteArray), (#[] : Array (ByteArray × ByteArray)))
    (fun (r, b) cid => pure (r.push cid, b))
    (fun (r, b) cid data => pure (r, b.push (cid, data)))
  let (#[root], #[(actualCid, block)]) := (roots, blocks)
    | throw (IO.userError "expected one mapping CAR block")
  unless root == actualCid do throw (IO.userError "mapping CAR root mismatch")
  let artifact ← IO.ofExcept (CborArtifact.unpack (← Car.decodeDagCbor block))
  let terms ← IO.ofExcept (artifact.readRoots ctx >>= List.mapM (asSort .bool))
  let [rax, rsp, cs] := terms | throw (IO.userError "expected three mapping roots")
  let holds (root : Expr ctx .bool) (g : BitVec 64) (h : Host) :=
    Eval.eval (.cons g (.cons h.base (.cons h.mem .nil))) root
  return fun g h => holds rax g.rax h && holds rsp g.rsp h && holds cs g.cs h

structure Observation where
  selector : String
  host : Host
  guest : Guest

private def loadObservations (path : System.FilePath) : IO (Array Observation) := do
  let input ← IO.ofExcept (Lean.Json.parse (← IO.FS.readFile path))
  let rows ← IO.ofExcept input.getArr?
  rows.mapM fun row => do
    let nat (j : Lean.Json) (k : String) := IO.ofExcept ((field j k).bind Lean.Json.getNat?)
    let selector ← IO.ofExcept ((field row "selector").bind Lean.Json.getStr?)
    let base ← nat row "base"
    let cells ← IO.ofExcept ((field row "registers").bind Lean.Json.getArr?)
    let cells ← cells.mapM fun cell => do
      let key ← IO.ofExcept ((field cell "id").bind Lean.Json.getStr?)
      let addr ← nat cell "address"
      let guest ← nat cell "guest"
      let raw ← IO.ofExcept ((field cell "bytes").bind Lean.Json.getArr?)
      let bytes ← raw.mapM fun x => do
        let n ← IO.ofExcept x.getNat?
        unless n < 256 do throw (IO.userError "expected a byte")
        pure (BitVec.ofNat 8 n)
      return (key, addr, guest, bytes)
    let #[("rax", ar, gr, br), ("rsp", as', gs, bs), ("cs", ac, gc, bc)] := cells
      | throw (IO.userError s!"{selector}: expected RAX, RSP and CS")
    unless ar == base && as' == base + 32 && ac == base + 208 &&
        br.size == 8 && bs.size == 8 && bc.size == 4 do
      throw (IO.userError s!"{selector}: captured reads do not cover the mapping")
    let atAddr (addr : BitVec 64) : BitVec 8 :=
      let n := addr.toNat
      if ar ≤ n && n < ar + br.size then br[n-ar]!
      else if as' ≤ n && n < as' + bs.size then bs[n-as']!
      else if ac ≤ n && n < ac + bc.size then bc[n-ac]!
      else 0
    return ⟨selector, ⟨BitVec.ofNat 64 base, atAddr⟩,
      ⟨BitVec.ofNat 64 gr, BitVec.ofNat 64 gs, BitVec.ofNat 64 gc⟩⟩

private def check (cut : Cut) (o : Observation) : IO Unit := do
  let g := o.guest
  unless cut.selector == o.selector && cut.view g o.host &&
      !cut.view { g with rax := g.rax ^^^ 1 } o.host &&
      !cut.view { g with rsp := g.rsp ^^^ 1 } o.host &&
      !cut.view { g with cs := g.cs ^^^ 1 } o.host do
    throw (IO.userError s!"{cut.selector}: boundary mapping failed")
  IO.println s!"{cut.selector}: three captured reads agree; three wrong guest values rejected"

def run (archive : String) (capture : System.FilePath) : IO Unit := do
  let view ← loadView archive
  let #[l₀, l₁, s₀, s₁] ← loadObservations capture
    | throw (IO.userError "expected four captured boundaries")
  for (p, start, stop) in [(loadProblem view, l₀, l₁), (stepProblem view, s₀, s₁)] do
    check p.entry start
    check p.exit stop

end QemuFsoaFixture

def main : List String → IO Unit
  | [archive, capture] => QemuFsoaFixture.run archive capture
  | _ => throw (IO.userError "usage: QemuFsoaFixture MAPPINGS.car OBSERVATIONS.json")
