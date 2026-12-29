module

public import Ayxg.LTS
public import RideauAyxg

@[expose] public section

set_option autoImplicit false

/- A relational Lean model of the Soteria-style nondet/assume boundary.
   This describes the contract; it does not invoke Soteria's OCaml engine. -/
namespace Handoff.Soteria

abbrev Proc (S A : Type) := S → A → S → Prop

def ret {S A : Type} (a : A) : Proc S A :=
  fun s r t => r = a ∧ t = s

def bind {S A B : Type} (p : Proc S A) (k : A → Proc S B) : Proc S B :=
  fun s b t => ∃ a u, p s a u ∧ k a u b t

def get {S : Type} : Proc S S := fun s a t => a = s ∧ t = s
def put {S : Type} (t : S) : Proc S Unit := fun _ _ u => u = t
def nondet {S A : Type} : Proc S A := fun s _ t => t = s
def assuming {S : Type} (p : Prop) : Proc S Unit := fun s _ t => p ∧ t = s

-- Guess the return and post-state together, then check their joint contract.
-- Neither nondet nor assume mutates the incoming state.
def spec {S A : Type} (R : S → A → S → Prop) : Proc S A :=
  bind get fun s =>
    bind (nondet : Proc S (A × S)) fun out =>
      bind (assuming (R s out.1 out.2)) fun _ =>
        bind (put out.2) fun _ => ret out.1

theorem spec_iff {S A : Type} (R : S → A → S → Prop) (s : S) (a : A) (t : S) :
    spec R s a t ↔ R s a t := by
  constructor
  · rintro ⟨i, s0, ⟨rfl, rfl⟩, ⟨⟨b, post⟩, s1, rfl,
      ⟨u, s2, ⟨h, rfl⟩, ⟨v, s3, rfl, ⟨rfl, rfl⟩⟩⟩⟩⟩
    exact h
  · intro h
    exact ⟨s, s, ⟨rfl, rfl⟩, (a, t), s, rfl, (), s, ⟨h, rfl⟩, (), t, rfl, ⟨rfl, rfl⟩⟩

/-- Direct image of concrete outcomes under the fixed state and return observations. -/
def abstractOutcomes {C V S A : Type} (view : C → S) (decode : V → A)
    (T : Proc C V) : Proc S A := fun s a t =>
  ∃ c v d, T c v d ∧ view c = s ∧ decode v = a ∧ view d = t

def concretizeOutcomes {C V S A : Type} (view : C → S) (decode : V → A)
    (R : Proc S A) : Proc C V := fun c v d => R (view c) (decode v) (view d)

def Included {C V : Type} (P Q : Proc C V) : Prop :=
  ∀ c v d, P c v d → Q c v d

theorem outcomes_adjunction {C V S A : Type} (view : C → S) (decode : V → A)
    (T : Proc C V) (R : Proc S A) :
    Included (abstractOutcomes view decode T) R ↔ Included T (concretizeOutcomes view decode R) := by
  constructor
  · intro h c v d step
    exact h _ _ _ ⟨c, v, d, step, rfl, rfl, rfl⟩
  · intro h s a t outcome
    obtain ⟨c, v, d, step, rfl, rfl, rfl⟩ := outcome
    exact h c v d step

/-- Each instance must prove coverage for its fixed backend, observations and contract. -/
structure CoveredBoundary {C V S A : Type} (T : Proc C V) (view : C → S)
    (decode : V → A) (R : Proc S A) : Prop where
  covers : Included (abstractOutcomes view decode T) R

theorem CoveredBoundary.admittedBySpec {C V S A : Type} {T : Proc C V} {view : C → S}
    {decode : V → A} {R : Proc S A} (h : CoveredBoundary T view decode R)
    {c v d} (step : T c v d) : spec R (view c) (decode v) (view d) :=
  (spec_iff R _ _ _).2 ((outcomes_adjunction view decode T R).1 h.covers c v d step)

def asLTS {S E : Type} (p : Proc S E) : Ayxg.LTS S E where
  Tr := p

def counterSpec (s r t : Nat) : Prop := r = s ∧ t = s + 1
def bump : Proc Nat Nat := spec counterSpec
def weakBump : Proc Nat Nat := spec (fun s _ t => t = s + 1)

def twice (p : Proc Nat Nat) : Proc Nat (Nat × Nat) :=
  bind p fun a => bind p fun b => ret (a, b)

theorem twice_iff (s t : Nat) (r : Nat × Nat) :
    twice bump s r t ↔ r = (s, s + 1) ∧ t = (s + 1) + 1 := by
  constructor
  · rintro ⟨a, u, ha, b, v, hb, hr, ht⟩
    rcases (spec_iff counterSpec _ _ _).mp ha with ⟨rfl, rfl⟩
    rcases (spec_iff counterSpec _ _ _).mp hb with ⟨rfl, rfl⟩
    exact ⟨hr, ht⟩
  · rintro ⟨rfl, rfl⟩
    exact ⟨s, s + 1, (spec_iff counterSpec _ _ _).mpr ⟨rfl, rfl⟩,
      s + 1, (s + 1) + 1, (spec_iff counterSpec _ _ _).mpr ⟨rfl, rfl⟩, rfl, rfl⟩

theorem strongRejectsDuplicate : ¬ twice bump 0 (0, 0) 2 := by
  intro h
  have bad := ((twice_iff 0 2 (0, 0)).mp h).1
  exact Nat.noConfusion (congrArg Prod.snd bad)

theorem weakAdmitsDuplicate : twice weakBump 0 (0, 0) 2 := by
  refine ⟨0, 1, ?_, 0, 2, ?_, rfl, rfl⟩
  · exact (spec_iff (fun s _ t => t = s + 1) 0 0 1).mpr rfl
  · exact (spec_iff (fun s _ t => t = s + 1) 1 0 2).mpr rfl

-- A contract-allowed step turns into an AYXG arrow, not a claim of native feasibility.
def bumpArrow (s : Nat) : (Handoff.ayxgRuns (asLTS bump)).Arr s (s + 1) :=
  show { ls : List Nat // (asLTS bump).IsTrace s ls (s + 1) } from
    ⟨[s], (Ayxg.LTS.IsTrace.singleton_iff).2
      ((spec_iff counterSpec s s (s + 1)).2 ⟨rfl, rfl⟩)⟩

theorem counterTrace : (asLTS bump).IsTrace 0 [0, 1] 2 :=
  ((Handoff.ayxgRuns (asLTS bump)).seq (bumpArrow 0) (bumpArrow 1)).property

#print axioms spec_iff
#print axioms strongRejectsDuplicate
#print axioms weakAdmitsDuplicate
#print axioms counterTrace

end Handoff.Soteria
