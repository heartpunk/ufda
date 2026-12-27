import BootstrapSketch
import VTDO
import RV64Observations

/-!
One linked Load → first selected Step, for any instruction and any admitted input.
The Equanimity monitor supplies the guest packet. A separate native implementation
supplies its semantics and the actual (possibly noisy) observations. Never infer
a capture from either semantics. The two views specify the faithful mappings
into G on the admitted domains. A substitution by itself cannot certify that
its author chose the correct architectural interpretation. The samples carry
no assumption of fidelity.

Use compareRun for one invocation, connect for repeated trials, and stabilize
when the VTDO hypotheses have been established. The executable scalar example
at the end exercises the receipt path without a live debugger.

Imports: Mupu BootstrapSketch (7be23d3ce33d8b6cf9ba10ba59914f16fd38c7b5),
VTDO (f056616c80af080df5d4fd411666743f303a5422), UFDA RV64Observations
(14e3a28b7554050167029ef9ccf0b86844bf0609) over the handoff modules in the
UFDA ee40580203bdae1df266b5b68849473de782ae5e build. No assumption of determinism or successful Load.
-/
namespace Ufda.NativeComparison

open Ayxg.QfAbv Heartpunk.Convergence Heartpunk.Convergence.ObserverSketch
open Mupu

set_option autoImplicit false
-- Each application supplies the same floating-point interpretation to both views.
set_option linter.concreteInstances false

/-- State at the cut, ordered effects, and simultaneous termination, if any. -/
abbrev Packet (S E D : Type) := S × List E × Option D

variable {R E D : Type} {G N : Ctx} [FPInterpretation]

def project (v : Fsoa.SymbolicView N G) (o : Packet (Env N) E D) :
    Packet (Env G) E D := (Subst.eval v o.1, o.2)

/-- Native semantics may have several outcomes or no exit at an entry.
The concrete entry stays visible to VTDO.Boundary.Covered. -/
def native (v : Fsoa.SymbolicView N G) (b : VTDO.Boundary R (Packet (Env N) E D)) :
    VTDO.Boundary R (Packet (Env G) E D) where
  State := b.State
  entry := b.entry
  firstExit s y := ∃ z, b.firstExit s z ∧ project v z = y

section Model
variable {c : Fsoa.Compiler.Problem} (p : Mupu.Problem c)
    (link : p.Handoff) (view : Fsoa.SymbolicView c.target G)

/-- Bind the request to both the guest Load arguments and the actual initializer. -/
abbrev Inputs := Env p.loadContext × Env p.source.inputContext
abbrev Entry := p.Loaded × p.source.History × p.source.State
abbrev Output (G : Ctx) := Packet (Env G) p.source.projection.Effect p.source.projection.Result

def entered (args : Inputs p) (s : Entry p) : Prop :=
  (s.1.input, s.1.valuation) = args ∧
  ∃ x, p.firstStep s.1 link s.2.1 s.2.2 x

/-- A prediction is computed from the actual history and finish. No separately
supplied output, event list or return code. -/
def prediction (s : Entry p) (h : p.source.History) (z : p.source.State) :
    Output p G :=
  let obs := p.source.projection.residualObservations
  (Subst.eval view (link.target.2.body.observation.read s.2.2 z),
    h.filterMap (fun (u,e,v) => obs.effect u e v), obs.result z)

def model (args : R → Inputs p) : VTDO.Boundary R (Output p G) where
  State := Entry p
  entry r := entered p link (args r)
  firstExit s out := ∃ h z,
    Extraction.exits (source := p.source) link.target.2.body.observation s.2.2 h z ∧
    prediction p link view s h z = out

/-- At an entered invocation the computed packets are precisely the projected
Equanimity returns, including their effects and termination. -/
theorem firstExit_iff (args : R → Inputs p) (s : Entry p) (x : Env c.target)
    (atStep : p.firstStep s.1 link s.2.1 s.2.2 x) (o : Output p G) :
    (model p link view args).firstExit s o ↔
      ∃ y, Subst.eval view y = o.1 ∧
        let run := p.source.residualRun link.target.2.body.observation.monitor s.2.2
        Futamura.Returns run.1 run.2 (true, s.2.2) o.2.1 (.inr ((x,y),o.2.2)) := by
  have enter := atStep.2.2.2.2
  constructor
  · rintro ⟨h,z,path,rfl⟩
    refine ⟨_, rfl, ?_⟩
    exact (BootstrapSketch.stepOutcomes (p := p) link.target.2 s.2.2 x _ enter _ _).2
      ⟨h,z,⟨enter,path,rfl⟩,rfl,rfl⟩
  · rintro ⟨y,read,returned⟩
    obtain ⟨h,z,step,events,status⟩ :=
      (BootstrapSketch.stepOutcomes (p := p) link.target.2 s.2.2 x y enter _ _).1 returned
    exact ⟨h,z,step.2.1,Prod.ext ((congrArg (Subst.eval view) step.2.2).trans read)
      (Prod.ext events status)⟩

/-- A run supplied by the executor is indexed by the very request it ran. -/
structure RunAt (args : Inputs p) where
  start : Entry p
  reached : entered p link args start
  history : p.source.History
  finish : p.source.State
  ran : Extraction.exits (source := p.source) link.target.2.body.observation
    start.2.2 history finish

def predict (args : R → Inputs p) (r : R) (run : RunAt p link (args r)) :
    {o // o ∈ (model p link view args).behavior r} :=
  ⟨prediction p link view run.start run.history run.finish, run.start, run.reached,
    run.history, run.finish, run.ran, rfl⟩

end Model

/-- Compare exactly the declared slots when their values have executable equality. -/
private def emptyEq : DecidableEq (Env []) := fun
  | .nil, .nil => isTrue rfl

private def consEq {d : Decl} {Γ : Ctx} [DecidableEq (Denote d.sort)]
    [DecidableEq (Env Γ)] : DecidableEq (Env (d :: Γ)) := fun
  | .cons x xs, .cons y ys =>
    if h : x = y then
      if t : xs = ys then isTrue (by cases h; cases t; rfl)
      else isFalse (by intro e; cases e; exact t rfl)
    else isFalse (by intro e; cases e; exact h rfl)

private def wordEq : (Γ : Ctx) → (∀ d ∈ Γ, ∃ w, d.sort = .bv w) → DecidableEq (Env Γ)
  | [], _ => emptyEq
  | d :: tail, h =>
    let head : DecidableEq (Denote d.sort) := by
      match he : d.sort with
      | .bv w => exact inferInstanceAs (DecidableEq (BitVec w))
      | .array .. | .bool | .fp .. | .roundingMode =>
        exfalso
        obtain ⟨_, bad⟩ := h d (by simp)
        rw [he] at bad
        contradiction
    @consEq d tail head (wordEq tail (fun a ha => h a (List.mem_cons_of_mem _ ha)))

scoped instance scalarEq : DecidableEq (Env RV64.scalar) :=
  wordEq _ (by
    intro d hd
    simp only [RV64.scalar, RV64.integer, RV64.words, RV64.machine, RV64.mode,
      List.mem_append, List.mem_map, List.mem_cons, List.not_mem_nil, or_false] at hd
    rcases hd with ((⟨_,_,rfl⟩ | rfl | rfl) | ⟨_,_,rfl⟩) <;> exact ⟨_,rfl⟩)

/-- Assemble the received values from #26 in the context's own order.
No reference state or prediction is an input. -/
def collect : {Γ : Ctx} → (∀ {s}, Var Γ s → Option (Denote s)) → CaptureResult (Env Γ)
  | [], _ => .ok .nil
  | _ :: _, f => do
    let some x := f .here | .error .incompleteRecord
    return .cons x (← collect (fun v => f (.there v)))

def fromSample {C : Type} (a : RV64.Sample C G) : CaptureResult (Env G) :=
  collect (fun v => a.sample ⟨_, v⟩)

omit [FPInterpretation] in
theorem collect_lookup {Γ : Ctx} (f : ∀ {s}, Var Γ s → Option (Denote s))
    (e : Env Γ) (ok : collect f = .ok e) {s} (i : Var Γ s) :
    f i = some (e.lookup i) := by
  induction Γ generalizing s with
  | nil => nomatch i
  | cons d tail ih =>
    cases a : f .here with
    | none => simp [collect, a] at ok
    | some x =>
      cases b : collect (Γ := tail) (fun j => f (.there j)) with
      | error why => simp [collect, a, b] at ok
      | ok xs =>
        simp [collect, a, b] at ok
        subst e
        cases i with
        | here => exact a
        | there j => exact ih _ _ b j

section Comparison

variable {O : Type}

/-- The two channels are independent inputs. A missing model run, an unattempted
native read and a rejected read all abstain. Keep the original attempts for audit. -/
def verdict [DecidableEq O] (predicted : Option O)
    (received : Option (CaptureResult O)) : Option Bool := do
  let expected ← predicted
  let actual ← received
  (compareCapture expected actual).toOption

open Handoff.Coordinates

/-- #27 ties a stop to its receipt. Its sample already uses #26's requested
slots. Keep the original stop externally, including rejected partial reads. -/
abbrev Stop (Cid C : Type) (b : Backend) (G : Ctx) :=
  CapturedStop Cid b C (Fsoa.Slot G) (fun i => Denote i.1)

def receive {Cid C : Type} {b : Backend}
    (attempt : Option (CaptureResult (Packet (Stop Cid C b G) E D))) :
    Option (CaptureResult (Packet (Env G) E D)) :=
  attempt.map fun result => do
    let (stop, effects, status) ← result
    return (← fromSample stop.capture, effects, status)

/-- One prediction against one native receipt. No probabilistic inputs.
The caller retains the receipt even if this comparison abstains. -/
def compareRun {Cid C : Type} {b : Backend} {c : Fsoa.Compiler.Problem}
    (p : Mupu.Problem c) (link : p.Handoff) (view : Fsoa.SymbolicView c.target G)
    (args : Inputs p) (run : Option (RunAt p link args))
    (receipt : Option (CaptureResult (Packet (Stop Cid C b G)
      p.source.projection.Effect p.source.projection.Result)))
    [DecidableEq (Output p G)] : Option Bool :=
  verdict (run.map fun a => prediction p link view a.start a.history a.finish)
    (receive receipt)

variable {Ω V : Type} (laws : ProbabilityOneLaws.{0,0} Ω)
    (versions : V → VTDO.Boundary R O) (reference : VTDO.Boundary R O)
    (atTime : Ω → Nat → V)
    (sample : ∀ ω n r, Option {o // o ∈ (versions (atTime ω n)).behavior r})
    (actual : Ω → Nat → R → Option (CaptureResult O))
    (found : Ω → Nat → R → Prop) [DecidableEq O]

/-- Compare the sampled prediction to the native return. Semantic correctness
compares all first exits and coverage, independently of both sampling channels.
Index the observed model by run and time so repeated attempts can disagree. -/
def process : Process where
  Run := Ω
  Case := R
  Model := Ω × Nat
  probability := laws
  modelAt := Prod.mk
  correct t r := r ∉ VTDO.bad (versions (atTime t.1 t.2)) reference
  observedCorrect t r :=
    verdict ((sample t.1 t.2 r).map Subtype.val) (actual t.1 t.2 r) = some true
  discovered := found

def compareNative : VerdictAt (process laws versions reference atTime sample actual found) :=
  fun ω n r => verdict ((sample ω n r).map Subtype.val) (actual ω n r)

omit [FPInterpretation] in
theorem observed_iff (ω : Ω) (n : Nat) (r : R) :
    (process laws versions reference atTime sample actual found).observedCorrect (ω,n) r ↔
    compareNative laws versions reference atTime sample actual found ω n r = some true :=
  Iff.rfl

end Comparison

/-- Plug in a family of annotated executions, a native boundary and a native
recorder. R is the shared request domain. Specialize V to Unit for one version. -/
def connect {Ω V Cid : Type} {C : R → Type} {b : Handoff.Coordinates.Backend} {c : Fsoa.Compiler.Problem} (p : Mupu.Problem c)
    (links : V → p.Handoff) (args : R → Inputs p)
    (view : Fsoa.SymbolicView c.target G) (nativeView : Fsoa.SymbolicView N G)
    (semantics : VTDO.Boundary R (Output p N))
    (laws : ProbabilityOneLaws.{0,0} Ω) (atTime : Ω → Nat → V)
    (execute : ∀ ω n r, Option (RunAt p (links (atTime ω n)) (args r)))
    (capture : Ω → Nat → (r : R) → Option (CaptureResult (Packet (Stop Cid (C r) b G)
      p.source.projection.Effect p.source.projection.Result)))
    (found : Ω → Nat → R → Prop) [DecidableEq (Output p G)] :
    Σ P : Process, VerdictAt P :=
  let versions := fun v => model p (links v) view args
  let sample := fun ω n r =>
    (execute ω n r).map (predict p (links (atTime ω n)) view args r)
  let actual := fun ω n r => receive (capture ω n r)
  let ref := native nativeView semantics
  ⟨process laws versions ref atTime sample actual found,
    compareNative laws versions ref atTime sample actual found⟩

/-- The process uses exactly the single-invocation comparison. -/
theorem compareRun_eq {Cid C : Type} {b : Handoff.Coordinates.Backend}
    {c : Fsoa.Compiler.Problem} (p : Mupu.Problem c) (link : p.Handoff)
    (view : Fsoa.SymbolicView c.target G) (args : R → Inputs p) (r : R)
    (run : Option (RunAt p link (args r)))
    (receipt : Option (CaptureResult (Packet (Stop Cid C b G)
      p.source.projection.Effect p.source.projection.Result)))
    [DecidableEq (Output p G)] :
    compareRun p link view (args r) run receipt =
      verdict ((run.map (predict p link view args r)).map Subtype.val) (receive receipt) := by
  cases run <;> rfl

open MeasureTheory

omit [FPInterpretation] in
/-- The same process and actual verdict feed both checked VTDO results.
No premise requires every returned reading to be true. -/
theorem stabilize (pair : Σ P : Process.{0,0,0}, VerdictAt P)
    [MeasurableSpace pair.1.Run] (μ : Measure pair.1.Run) [IsProbabilityMeasure μ]
    (transfer : ∀ p : pair.1.Run → Prop, (∀ᵐ ω ∂μ, p ω) → pair.1.probability.AlmostSure p)
    (finiteSum : ∀ x, (∑' n, μ {ω | pair.2 ω n x = some true ∧
      ¬ pair.1.correct (pair.1.modelAt ω n) x}) ≠ ⊤)
    (retain : A01MonotonicRetention pair.1)
    (discover : SuffixDiscovery pair.1 pair.2)
    (repair : SuffixRepair pair.1 pair.2) :
    T01CasewiseStabilization pair.1 :=
  case_eventually_always_correct_of_suffix pair.1 pair.2 retain discover repair
    (VTDO.eventual_positive_soundness_of_finite_false_pass_sum pair.1 pair.2 μ transfer finiteSum)

-- Synthetic receipts exercise all 38 scalar slots. Only PC varies.
private def fixtureValue : (s : TermSort) → Option (Denote s)
  | .bv w => some (BitVec.ofNat w (if w = 8 then 64 else 0))
  | _ => none

private def fixture (pc : Option (BitVec 64)) : Stop String Unit .liveGdb RV64.scalar :=
  ⟨⟨⟨"fixture", ⟨1,0,1⟩⟩, (), .other, none, ⟨"fixture"⟩⟩,
    ⟨⟨1,0,1⟩, (), none, none, fun
      | ⟨_, .here⟩ => pc
      | ⟨s, .there _⟩ => fixtureValue s⟩, rfl⟩

private def checkReceipt (pc : Option (BitVec 64)) (events : List Nat) (result : Option Nat) :
    Option Bool := do
  let e ← (fromSample (fixture (some 4096)).capture).toOption
  verdict (some (e, [1,2], some 0)) (receive (some (.ok (fixture pc, events, result))))

#guard checkReceipt (some 4096) [1,2] (some 0) == some true
#guard checkReceipt (some 4100) [1,2] (some 0) == some false
#guard checkReceipt (some 4096) [2,1] (some 0) == some false
#guard checkReceipt (some 4096) [1,2] none == some false
#guard checkReceipt none [1,2] (some 0) == none
example : verdict (some 19) none = none := by decide

#print axioms firstExit_iff
#print axioms compareRun_eq
#print axioms connect
#print axioms stabilize
#print axioms collect_lookup
#print axioms scalarEq
end Ufda.NativeComparison
