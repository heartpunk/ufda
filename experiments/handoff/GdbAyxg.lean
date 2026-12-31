module

public import Myvu.Gdb
public import LayerOneSketch
public import Fsoa.Compiler

@[expose] public section

namespace Handoff.Gdb

set_option autoImplicit false

namespace Example

def counter : Binding Nat Unit Unit Unit (fun _ => Nat) where
  machine := Director.Counter.backend.machine
  compatible _ _ := True
  read _ n _ := some n

def stop (seq value : Nat) : Capture Unit Unit (fun _ => Nat) :=
  ⟨⟨1, 0, seq⟩, (), none, none, fun _ => some value⟩

def run : Resume Unit Unit (fun _ => Nat) :=
  ⟨stop 0 3, .nextStop, stop 1 4, rfl, rfl, by decide⟩

theorem fitsStop (seq n : Nat) : counter.fits (stop seq n) n := by
  refine ⟨trivial, ?_⟩
  intro p v h
  exact h

def witness : Explained counter run where
  path := ⟨3, [((), 4)], 4⟩
  legal := ⟨fitsStop 0 3, Ayxg.LTS.IsTrace.singleton_iff.2 ⟨rfl, rfl⟩⟩
  finish := fitsStop 1 4

example : (Director.protocol (counter.director ())).IsTrace
    (.paused 1 3 (stop 0 3).directorStop)
    [.resume (some 0) .nextStop, .stopped [()] (stop 1 4).directorStop]
    (.paused 1 4 (stop 1 4).directorStop) :=
  witness.director trivial trivial

example : ¬ (Director.Until.branchCount 10).after (stop 0 3).directorStop := by
  rintro ⟨n, h, _⟩
  cases h

example : 4 ∈ strictFrom counter (stop 0 3) (fun p => some p.finish) :=
  witness.strict (fun p => some p.finish) 4 rfl

example : ¬ counter.fits (stop 0 3) 4 := by
  intro h
  cases h.2 () 3 rfl

end Example

section
open Ayxg.QfAbv Ayxg.LTS.QfAbv Fsoa Equanimity.LayerOne
set_option linter.concreteInstances false

/- Replay the same FSOA invocation monitor used by symbolic execution. -/
namespace Target
variable [FPInterpretation] {H I O : Ctx} {E : Type} (t : Compiler.Monitor Unit H I O)

def realizes (m : SymbolicTransitionSystem Unit H E)
    (start : Config Unit H) (history : Plumbing.History (Config Unit H) E)
    (finish : Config Unit H) (input : Env I) (output : Env O) : Prop :=
  t.entry.Holds start ∧
  Plumbing.Segment m.toLTS.Tr (t.matchedExit start.env) true start history finish ∧
  t.readPacket start.env finish.env = (input, output)

-- A repeated dispatch can match at the very same state after one real edge.
theorem dispatch (m : SymbolicTransitionSystem Unit H E) (s : Config Unit H) (e : E)
    (loop : m.toLTS.Tr s e s) (entry : t.entry.Holds s)
    (initial : ¬ t.matchedExit s.env true s) (returned : t.matchedExit s.env false s) :
    (¬ Plumbing.Segment m.toLTS.Tr (t.matchedExit s.env) true s [] s) ∧
    realizes t m s [(s,e,s)] s (t.readPacket s.env s.env).1 (t.readPacket s.env s.env).2 := by
  refine ⟨?_, entry, .advance initial loop (.here returned), rfl⟩
  intro path
  cases path with
  | here h => exact initial h

/-- Test exactly the first exit on a recorded sequence of destinations.
The enclosing runsFrom check supplies edge legality and the final state. -/
def endsAtFirstExit (start : Config Unit H) :
    Bool → Config Unit H → List (E × Config Unit H) → Bool
  | first, now, [] => Eval.evalBool (t.bound start.env now.env) ((t.exit first).formulaAt ())
  | first, now, (_, next) :: rest =>
    !(Eval.evalBool (t.bound start.env now.env) ((t.exit first).formulaAt ())) &&
      endsAtFirstExit start false next rest

def decode : Decode (Config Unit H) E (Env I × Env O) := fun path =>
  if Eval.evalBool path.start.env (t.entry.formulaAt ()) &&
      endsAtFirstExit t path.start true path.start path.labels then
    some (t.readPacket path.start.env path.finish.env)
  else none

def historyFrom {S : Type} : S → List (E × S) → Plumbing.History S E
  | _, [] => []
  | s, (e,u) :: rest => (s,e,u) :: historyFrom u rest

theorem ends_iff (m : SymbolicTransitionSystem Unit H E) (start : Config Unit H)
    {s z : Config Unit H} {events : List (E × Config Unit H)}
    (legal : (S2e.recordDestinations m.toLTS).IsTrace s events z) (first : Bool) :
    endsAtFirstExit t start first s events = true ↔
      Plumbing.Segment m.toLTS.Tr (t.matchedExit start.env) first s (historyFrom s events) z := by
  induction legal generalizing first with
  | nil =>
    constructor
    · exact fun h => .here h
    · intro h
      cases h with
      | here yes => exact yes
  | cons ev tail step _ ih =>
    rcases ev with ⟨e,u⟩
    obtain ⟨edge, eq⟩ := step
    change u = _ at eq
    subst u
    rw [endsAtFirstExit, Bool.and_eq_true, Bool.not_eq_true', ← Bool.not_eq_true, ih, historyFrom]
    constructor
    · exact fun ⟨no, rest⟩ => .advance no edge rest
    · intro h
      cases h with
      | advance no _ rest => exact ⟨no, rest⟩

theorem decode_iff (m : SymbolicTransitionSystem Unit H E)
    (p : NativeTrace (Config Unit H) E)
    (legal : (S2e.recordDestinations m.toLTS).IsTrace p.start p.labels p.finish)
    (x : Env I) (y : Env O) :
    decode t p = some (x,y) ↔
      realizes t m p.start (historyFrom p.start p.labels) p.finish x y := by
  simp only [decode, apply_ite (· = some (x,y)), Option.some.injEq,
    reduceCtorEq, ite_false_right, Bool.and_eq_true, ends_iff t m p.start legal,
    realizes, and_assoc, Region.Holds]

end Target
end
end Handoff.Gdb
