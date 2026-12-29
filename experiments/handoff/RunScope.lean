module

public import RideauAyxg
public import S2eConsistency
public import ToolCoordinates

@[expose] public section

set_option autoImplicit false

namespace Handoff.RunScope

open Coordinates

/-- A finite computation with both endpoints. -/
structure Computation (system : Runs) where
  start : system.State
  finish : system.State
  path : system.Arr start finish

/-- Observable endpoints, with the full concrete arrow between them. -/
structure Segment (system : Runs) (visible : system.State → Prop) where
  start : Cut system visible
  finish : Cut system visible
  path : system.Arr start.val finish.val

variable {concrete abstractSystem : Runs} {visible : concrete.State → Prop}

def observe (interpretation : Interpretation concrete abstractSystem visible)
    (segment : Segment concrete visible) : Computation abstractSystem :=
  ⟨interpretation.state segment.start, interpretation.state segment.finish,
    interpretation.arrow (x := segment.start) (y := segment.finish) segment.path⟩

/-- UFDA's powerset adjunction over Rideau's arrow map. Realization from a
specified concrete start is a separate question (Handoff.Realizes). -/
theorem observationConnection (interpretation : Interpretation concrete abstractSystem visible) :
    GaloisConnection (Set.image (observe interpretation))
      (Set.preimage (observe interpretation)) :=
  S2e.observationGC _

/-- The recording identifies a run, including its occurrence identity.
The two stops are occurrences within that recording, even on repeated visits.
Resolving these addresses against the recording is a separate operation. -/
structure RunReference (Cid : Type) where
  recording : Ref Cid .capturedData
  backend : Backend
  firstStop : Ref Cid (.stop backend)
  lastStop : Ref Cid (.stop backend)

variable {Cid : Type}

/-- A lookup can fail. A reference alone provides no execution evidence. -/
abbrev Archive (Cid : Type) (system : Runs) (visible : system.State → Prop) :=
  RunReference Cid → Option (Segment system visible)

inductive Query (Cid : Type) (system : Runs) (observable : system.State → Prop)
    (abstractSystem : Runs) where
  | runClass (allowed : Set (Computation abstractSystem))
  | particular (archive : Archive Cid system observable) (reference : RunReference Cid)

/-- Class reasoning needs no archive. A particular answer is indexed by
both the archive and the requested reference. -/
def Answer (interpretation : Interpretation concrete abstractSystem visible) :
    Query Cid concrete visible abstractSystem → Type
  | .runClass allowed => ↥(Set.preimage (observe interpretation) allowed)
  | .particular archive reference =>
      { segment : Segment concrete visible // archive reference = some segment }

def lookup (interpretation : Interpretation concrete abstractSystem visible)
    (archive : Archive Cid concrete visible) (reference : RunReference Cid) :
    Option (Answer interpretation (.particular archive reference)) :=
  match found : archive reference with
  | none => none
  | some segment => some ⟨segment, found⟩

end Handoff.RunScope
