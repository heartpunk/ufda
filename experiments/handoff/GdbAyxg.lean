module

public import RideauAyxg
public import SoteriaBoundary
public import S2eConsistency
public import DhyveDirector
public import LayerOneSketch
public import Fsoa.Compiler
public import Mathlib.Data.Set.Image

@[expose] public section

set_option autoImplicit false

namespace Handoff.Gdb

/-- Capture provenance. Start a new epoch on rewind, restore or debugger edits;
equal printed values are not evidence of uninterrupted execution. -/
structure StopKey where
  inferior : Nat
  epoch : Nat
  seq : Nat

structure Capture (Context Probe : Type) (Value : Probe → Type) where
  key : StopKey
  context : Context
  probe : Option Nat
  branchCount : Option Nat
  sample : (p : Probe) → Option (Value p)

def Capture.directorStop {C P : Type} {V : P → Type} (w : Capture C P V) :
    Director.Stop := ⟨w.key.seq, w.branchCount, w.probe⟩

/-- A collector reports a command and its resulting stop. The type checks
provenance and order; it does not infer a resume from two matching snapshots. -/
structure Resume (C P : Type) (V : P → Type) where
  before : Capture C P V
  target : Director.Until
  after : Capture C P V
  sameInferior : before.key.inferior = after.key.inferior
  sameEpoch : before.key.epoch = after.key.epoch
  forward : before.key.seq < after.key.seq

/-- The probe compiler lives here, not in AYXG's model. Context can bind
an executable/map and thread, without prescribing QEMU registers or addresses. -/
structure Binding (S L C P : Type) (V : P → Type) where
  machine : Ayxg.LTS S L
  compatible : C → S → Prop
  read : C → S → (p : P) → Option (V p)

variable {S L C P : Type} {V : P → Type}

def Binding.fits (g : Binding S L C P V) (w : Capture C P V) (s : S) : Prop :=
  g.compatible w.context s ∧
    ∀ (p : P) (v : V p), w.sample p = some v → g.read w.context s p = some v

def Binding.starts (g : Binding S L C P V) (w : Capture C P V) : Set S :=
  {s | g.fits w s}

abbrev NativeTrace (S L : Type) := S2e.Trace S (L × S)

/-- The boundary decoder can inspect intermediate states, e.g. for first-exit
semantics. It returns none for prefixes/non-boundary traces, not a fake reply. -/
abbrev Decode (S L A : Type) := NativeTrace S L → Option A

/-- One candidate explaining a recorded resume, not an assertion that GDB
observed these complete internal states. -/
structure Explained (g : Binding S L C P V) (r : Resume C P V) where
  path : NativeTrace S L
  legal : path ∈ S2e.runsFrom g.machine (g.starts r.before)
  finish : g.fits r.after path.finish

def Explained.rideau {g : Binding S L C P V} {r : Resume C P V} (x : Explained g r) :
    (ayxgRuns g.machine).Arr x.path.start x.path.finish :=
  ⟨x.path.labels.map Prod.fst, S2e.eraseDestinations x.legal.2⟩

/-- Interpret an explanation of this resume when both endpoints are visible. -/
def Explained.readArrow {g : Binding S L C P V} {r : Resume C P V}
    {B : Runs} {visible : S → Prop} (x : Explained g r)
    (i : Interpretation (ayxgRuns g.machine) B visible)
    (entry : visible x.path.start) (exit : visible x.path.finish) :
    B.Arr (i.state ⟨x.path.start, entry⟩) (i.state ⟨x.path.finish, exit⟩) :=
  i.arrow (x := ⟨_, entry⟩) (y := ⟨_, exit⟩) x.rideau

theorem Explained.explains {g : Binding S L C P V} {r : Resume C P V}
    (x : Explained g r) :
    Explains g.machine g.fits r.before r.after x.rideau.val :=
  ⟨x.path.start, x.path.finish, x.legal.1, x.rideau.property, x.finish⟩

/-- A Rideau lift has to start from the independently fixed full state;
compatibility of the recorded observations alone does not fix that state. -/
theorem liftStartsHere {g : Binding S L C P V} {A : Runs} {visible : S → Prop}
    (i : Interpretation (ayxgRuns g.machine) A visible)
    {start : Cut (ayxgRuns g.machine) visible} {finish : A.State}
    {f : A.Arr (i.state start) finish}
    (lift : Realizes i start f) (w : Capture C P V) (known : g.fits w start.val) :
    ∃ t, g.fits w start.val ∧ g.machine.IsTrace start.val lift.path.val t :=
  ⟨lift.finish.val, known, lift.path.property⟩

def Binding.director (g : Binding S L C P V) (context : C) :
    Director.Backend S L P (Sigma V) where
  machine := g.machine
  read s p := (g.read context s p).map fun v => ⟨p, v⟩
  write _ _ _ := none

theorem Explained.director {g : Binding S L C P V} {r : Resume C P V}
    (x : Explained g r)
    (allowed : r.target.after r.before.directorStop)
    (reached : r.target.reached r.after.directorStop) :
    (Director.protocol (g.director r.before.context)).IsTrace
      (.paused r.before.key.inferior x.path.start r.before.directorStop)
      [.resume (some r.before.key.seq) r.target, .stopped x.rideau.val r.after.directorStop]
      (.paused r.before.key.inferior x.path.finish r.after.directorStop) :=
  .cons _ _ (.resume rfl allowed)
    (.cons _ _ (.stopped x.rideau.property reached) (.nil _))

/-- Range over all starts compatible with the earlier stop. The observed
later stop constrains a witness, not the domain of alternate continuations. -/
def strictFrom {A : Type} (g : Binding S L C P V) (w : Capture C P V)
    (decode : Decode S L A) : Set A :=
  {a | some a ∈ S2e.globallyFeasible g.machine (g.starts w) decode}

theorem Explained.strict {A : Type} {g : Binding S L C P V} {r : Resume C P V}
    (x : Explained g r) (decode : Decode S L A) (a : A) (h : decode x.path = some a) :
    a ∈ strictFrom g r.before decode :=
  ⟨x.path, x.legal, h⟩

/-- Same paths and decoder as strictFrom, retaining pre/post state for effects. -/
def outcomesFrom {A : Type} (g : Binding S L C P V) (w : Capture C P V)
    (decode : Decode S L A) : Soteria.Proc S A :=
  fun s a t => ∃ ls,
    (⟨s, ls, t⟩ : NativeTrace S L) ∈ S2e.runsFrom g.machine (g.starts w) ∧
    decode ⟨s, ls, t⟩ = some a

theorem strict_iff_outcome {A : Type} (g : Binding S L C P V) (w : Capture C P V)
    (decode : Decode S L A) (a : A) :
    a ∈ strictFrom g w decode ↔ ∃ s t, outcomesFrom g w decode s a t := by
  constructor
  · rintro ⟨⟨s, ls, t⟩, hp, ha⟩
    exact ⟨s, t, ls, hp, ha⟩
  · rintro ⟨s, t, ls, hp, ha⟩
    exact ⟨⟨s, ls, t⟩, hp, ha⟩

theorem Explained.soteria {A T B : Type} {g : Binding S L C P V} {r : Resume C P V}
    (x : Explained g r) (decode : Decode S L A) (a : A) (h : decode x.path = some a)
    (view : S → T) (reply : A → B) (spec : Soteria.Proc T B)
    (covered : Soteria.CoveredBoundary (outcomesFrom g r.before decode) view reply spec) :
    Soteria.spec spec (view x.path.start) (reply a) (view x.path.finish) :=
  covered.admittedBySpec ⟨x.path.labels, x.legal, h⟩


/-- Inspect is a controller observation, not another native transition. -/
theorem observedInspect (g : Binding S L C P V) (w : Capture C P V) (s : S)
    (fit : g.fits w s) (p : P) (v : V p) (read : w.sample p = some v) :
    (Director.protocol (g.director w.context)).Tr
      (.paused w.key.inferior s w.directorStop) (.inspect p ⟨p, v⟩)
      (.paused w.key.inferior s w.directorStop) :=
  .inspect (by simp [Binding.director, fit.2 p v read])

/-- To use consecutive recorded segments, both the shared capture and the
full middle model state must agree. Equal displayed registers are not enough. -/
structure Join {g : Binding S L C P V} {r₁ r₂ : Resume C P V}
    (x : Explained g r₁) (y : Explained g r₂) : Prop where
  sameCapture : r₁.after = r₂.before
  sameState : x.path.finish = y.path.start

theorem Join.continuous {g : Binding S L C P V} {r₁ r₂ : Resume C P V}
    {x : Explained g r₁} {y : Explained g r₂} (join : Join x y) :
    Explains g.machine g.fits r₁.before r₂.after (x.rideau.val ++ y.rideau.val) := by
  refine ⟨x.path.start, y.path.finish, x.legal.1, ?_, y.finish⟩
  apply x.rideau.property.append
  rw [join.sameState]
  exact y.rideau.property

/-- S2E's RC-LC dependency check is an additional obligation. A Soteria
outcome contract alone does not justify continuing the concrete environment. -/
theorem localWithContract {A T : Type} {spec : Soteria.Proc T A} {before after : T}
    {reply : A} {depends : Prop} (admitted : Soteria.spec spec before reply after)
    (independent : ¬ depends) :
    S2e.localResume (spec before) depends reply after :=
  ⟨(Soteria.spec_iff spec before reply after).mp admitted, independent⟩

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
