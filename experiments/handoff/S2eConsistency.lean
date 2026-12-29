module

public import Ayxg.LTS
public import Mathlib.Data.Set.Image
public import Mathlib.Order.GaloisConnection.Defs

@[expose] public section

set_option autoImplicit false

namespace Handoff.S2e

/-- Observable trace data. A witness still has to satisfy AYXG's trace relation. -/
structure Trace (S L : Type) where
  start : S
  labels : List L
  finish : S

/-- Record intermediate native states so an observation can distinguish
runs with the same ordinary labels and endpoints. -/
def recordDestinations {S L : Type} (sys : Ayxg.LTS S L) : Ayxg.LTS S (L × S) where
  Tr s event t := sys.Tr s event.1 t ∧ event.2 = t

theorem eraseDestinations {S L : Type} {sys : Ayxg.LTS S L}
    {s t : S} {events : List (L × S)}
    (h : (recordDestinations sys).IsTrace s events t) :
    sys.IsTrace s (events.map Prod.fst) t := by
  induction h with
  | nil => exact .nil _
  | cons event tail step _ ih => exact .cons event.1 (tail.map Prod.fst) step.1 ih

def runsFrom {S L : Type} (sys : Ayxg.LTS S L) (initial : Set S) :
    Set (Trace S (L × S)) :=
  {p | p.start ∈ initial ∧ (recordDestinations sys).IsTrace p.start p.labels p.finish}

/-- Use a supplied observation of the unit; this can forget environment
steps. The adjunction does not make a locally admitted path realizable. -/
theorem observationGC {C U : Type} (observe : C → U) :
    GaloisConnection (Set.image observe) (Set.preimage observe) :=
  fun _ _ => Set.image_subset_iff

def globallyFeasible {S L U : Type} (system : Ayxg.LTS S L) (initial : Set S)
    (observe : Trace S (L × S) → U) : Set U :=
  observe '' runsFrom system initial

/-- The same inclusion can be checked on each concrete trace instead of
first constructing the set of observed unit traces. -/
theorem coverage_iff {S L U : Type} (system : Ayxg.LTS S L) (initial : Set S)
    (observe : Trace S (L × S) → U) (admitted : Set U) :
    globallyFeasible system initial observe ⊆ admitted ↔
      ∀ p, p ∈ runsFrom system initial → observe p ∈ admitted := by
  exact (observationGC observe) _ _

/-- The path bounds from §3.1. The middle RC-OC bound keeps the unit's
ordinary data constraints but does not require the environment's API contract. -/
structure Feasible (P : Type) where
  global : Set P
  localAPI : Set P
  freeBoundary : Set P
  controlOnly : Set P
  global_local : global ⊆ localAPI
  local_free : localAPI ⊆ freeBoundary
  free_control : freeBoundary ⊆ controlOnly

inductive Mode where
  | scCE | scUE | scSE | rcLC | rcOC | rcCC

inductive Scope where
  | concreteInputs | unitConstraints | systemConstraints

/-- What information can drive exploration in the three strict models.
Their consistency requirement is identical. -/
def strictScope : Mode → Option Scope
  | .scCE => some .concreteInputs
  | .scUE => some .unitConstraints
  | .scSE => some .systemConstraints
  | .rcLC | .rcOC | .rcCC => none

def Consistent {P : Type} (f : Feasible P) (admitted : Set P) : Prop :=
  admitted ⊆ f.global

def Complete {P : Type} (f : Feasible P) (admitted : Set P) : Prop :=
  f.global ⊆ admitted

/-- Path guarantees, not the exploration algorithm. Equality for SC-SE,
RC-OC and RC-CC describes the ideal, exhaustive result. RC-LC is just
bounded by the locally feasible paths: its aborts can lose real runs. -/
def Meets {P : Type} (f : Feasible P) (mode : Mode) (admitted : Set P) : Prop :=
  match mode with
  | .scCE | .scUE => Consistent f admitted
  | .scSE => admitted = f.global
  | .rcLC => admitted ⊆ f.localAPI
  | .rcOC => admitted = f.freeBoundary
  | .rcCC => admitted = f.controlOnly

theorem scSE_both {P : Type} {f : Feasible P} {admitted : Set P}
    (h : Meets f .scSE admitted) : Consistent f admitted ∧ Complete f admitted := by
  change admitted = f.global at h
  subst admitted
  exact ⟨fun _ hp => hp, fun _ hp => hp⟩

theorem rcOC_complete {P : Type} {f : Feasible P} {admitted : Set P}
    (h : Meets f .rcOC admitted) : Complete f admitted := by
  change admitted = f.freeBoundary at h
  subst admitted
  exact fun _ hp => f.local_free (f.global_local hp)

theorem rcCC_complete {P : Type} {f : Feasible P} {admitted : Set P}
    (h : Meets f .rcCC admitted) : Complete f admitted := by
  change admitted = f.controlOnly at h
  subst admitted
  exact fun _ hp => f.free_control (f.local_free (f.global_local hp))

/-- SC-UE, §3.2.1: once a concrete environment call uses this choice, keep
only valuations consistent with it. This is not a soft speculative choice. -/
def commitChoice {Ω V : Type} (running : Set Ω) (arg : Ω → V) (chosen : V) :
    Set Ω :=
  {w | w ∈ running ∧ arg w = chosen}

theorem commitChoice_preserves {Ω V : Type} {running : Set Ω} {arg : Ω → V}
    {chosen : V} (w : Ω) (hw : w ∈ running) (hv : arg w = chosen) :
    w ∈ commitChoice running arg chosen := ⟨hw, hv⟩

/-- RC-LC, §3.2.2: return value and side effects satisfy the API constraint
together. A downstream environment branch that depends on injected data
rejects this continuation. Tracking that dependence is the backend's job. -/
def localResume {Reply Effects : Type} (api : Reply → Effects → Prop)
    (envBranchDepends : Prop) (reply : Reply) (effects : Effects) : Prop :=
  api reply effects ∧ ¬ envBranchDepends

namespace Alloc

inductive State where
  | entry | exit

structure Outcome where
  failed : Bool
  nonnull : Bool

def ok : Outcome := ⟨false, true⟩
def failNull : Outcome := ⟨true, false⟩
def failNonnull : Outcome := ⟨true, true⟩

-- The recorded environment succeeds. The API also permits failure with null.
def environment : Ayxg.LTS State Outcome where
  Tr s answer t := s = .entry ∧ answer = ok ∧ t = .exit

def allocAPI (failed nonnull : Bool) : Prop :=
  failed = true → nonnull = false

theorem recordedSuccess :
    environment.IsTrace .entry [ok] .exit :=
  Ayxg.LTS.IsTrace.singleton_iff.2 ⟨rfl, rfl, rfl⟩

theorem failureWithNullCanResume :
    localResume allocAPI False failNull.failed failNull.nonnull := by
  exact ⟨fun _ => rfl, id⟩

theorem failureWithNullIsNotThisNativeTrace :
    ¬ environment.IsTrace .entry [failNull] .exit := by
  intro h
  have heq : failNull = ok := (Ayxg.LTS.IsTrace.singleton_iff.1 h).2.1
  have impossible : true = false := congrArg Outcome.failed heq
  cases impossible

theorem failureWithPointerForbidden :
    ¬ localResume allocAPI False failNonnull.failed failNonnull.nonnull := by
  intro h
  have impossible : true = false := h.1 rfl
  cases impossible

theorem dependentEnvironmentBranchStops :
    ¬ localResume allocAPI True failNull.failed failNull.nonnull := by
  intro h
  exact h.2 trivial

-- An example of forgetting the system endpoints. The witness for a unit
-- outcome is still a trace starting at the concrete entry.
def observedReplies : Set (List Outcome) :=
  globallyFeasible environment {s | s = .entry} (fun p => p.labels.map Prod.fst)

theorem successHasSystemWitness : [ok] ∈ observedReplies :=
  ⟨⟨.entry, [(ok, .exit)], .exit⟩, ⟨rfl,
    Ayxg.LTS.IsTrace.singleton_iff.2 ⟨⟨rfl, rfl, rfl⟩, rfl⟩⟩, rfl⟩

end Alloc

end Handoff.S2e
