module

public import GdbAyxg

@[expose] public section

set_option autoImplicit false

namespace Handoff.Coordinates

inductive Backend where
  | liveGdb | rrReplay | rewindVm

/-- Kinds are checked here; the caller supplies the CID representation.
This sketch does not parse CIDs, encode blocks, or verify their contents. -/
inductive ObjectKind where
  | elf | debugBundle | loadMap
  | rrTrace | rewindRecording
  | probe | nativeExpression
  | ayxgModel | ayxgCut | ayxgEdge | binding
  | interface | inputDomain | observationView | outcomeRelation
  | contract | proof | capturedData
  | stop (backend : Backend)

structure Ref (Cid : Type) (_kind : ObjectKind) where
  cid : Cid

/-- A live handle is scoped to one debugger session and backend. Its validity
at the time of resume is a backend check, not a property of serialized bytes. -/
structure StopToken (_backend : Backend) where
  session : String
  stopKey : Gdb.StopKey

structure RrEvent (Cid : Type) where
  trace : Ref Cid .rrTrace
  lastCompleted : Nat

structure RrPosition (Cid : Type) where
  event : RrEvent Cid
  tid : Nat
  threadTicks : Nat

structure RewindCheckpoint (Cid : Type) where
  recording : Ref Cid .rewindRecording
  runId : String
  step : Nat

structure RewindStopContext (Cid : Type) where
  restoredFrom : RewindCheckpoint Cid
  -- No claim that the later GDB hit is itself an exported replay coordinate.

def BackendContext (Cid : Type) : Backend → Type
  | .liveGdb => Unit
  | .rrReplay => RrPosition Cid
  | .rewindVm => RewindStopContext Cid

/-- Index of a PT_LOAD entry in the ELF program header table and offset from its virtual
base. A load map resolves a runtime address; the raw PC is not the site ID. -/
structure NativeSite (Cid : Type) where
  image : Ref Cid .elf
  segment : Nat
  offset : Nat

structure LocatedSite (Cid : Type) where
  site : NativeSite Cid
  loadMap : Ref Cid .loadMap
  pc : Nat

inductive DwarfSection where
  | info | types | infoDwo | typesDwo

structure DieRef (Cid : Type) where
  bundle : Ref Cid .debugBundle
  sectionKind : DwarfSection
  unitOffset : Nat
  dieOffset : Nat

structure DwarfContext (Cid : Type) where
  scope : DieRef Cid
  inlineStack : List (DieRef Cid)

inductive StopReason (Cid : Type) where
  | probe (probe : Ref Cid .probe)
  | signal (number : Nat)
  | exited (status : Int)
  | other

structure StopReceipt (Cid : Type) (backend : Backend) where
  token : StopToken backend
  position : BackendContext Cid backend
  reason : StopReason Cid
  location : Option (LocatedSite Cid)
  observations : Ref Cid .capturedData

/-- Bind to the existing typed GDB samples without changing the collector or
treating rr/RewindVM coordinates as ordinary GDB stop sequence numbers. -/
structure CapturedStop (Cid : Type) (backend : Backend)
    (Context Probe : Type) (Value : Probe → Type) where
  receipt : StopReceipt Cid backend
  capture : Gdb.Capture Context Probe Value
  sameStopKey : capture.key = receipt.token.stopKey

inductive ProbePhase where
  | before | after

structure ProbeSpec (Cid : Type) where
  expression : Ref Cid .nativeExpression
  phase : ProbePhase

inductive ModelPoint (Cid : Type) where
  | cut (cut : Ref Cid .ayxgCut)
  | edge (edge : Ref Cid .ayxgEdge)

structure ModelSite (Cid : Type) where
  model : Ref Cid .ayxgModel
  point : ModelPoint Cid

/-- A cross-reference is independently addressable. It states what a later
checker must justify, not that DWARF and AYXG already agree. -/
structure ProbeBinding (Cid : Type) where
  probe : Ref Cid .probe
  native : NativeSite Cid
  dwarf : Option (DwarfContext Cid)
  modeled : ModelSite Cid

/-- Only the declared interface, input domain, view and promised outcomes
belong in the contract's identity. A model and a proof are linked separately. -/
structure ContractSpec (Cid : Type) where
  interface : Ref Cid .interface
  domain : Ref Cid .inputDomain
  view : Ref Cid .observationView
  outcomes : Ref Cid .outcomeRelation

structure ConformanceClaim (Cid : Type) where
  contract : Ref Cid .contract
  model : Ref Cid .ayxgModel
  proof : Ref Cid .proof

/-- A replay anchor is sufficient to request a search, not a proof that the
event/tick pair or the starting VM step names the eventual breakpoint hit. -/
inductive StartPoint (Cid : Type) : Backend → Type where
  | paused {backend : Backend} (token : StopToken backend) : StartPoint Cid backend
  | rr (event : RrEvent Cid) : StartPoint Cid .rrReplay
  | rewind (checkpoint : RewindCheckpoint Cid) : StartPoint Cid .rewindVm

inductive Direction where
  | forward | backward

structure ResumeToProbe (Cid : Type) (backend : Backend) where
  start : StartPoint Cid backend
  probe : Ref Cid .probe
  direction : Direction

inductive PrefixGoal (Cid : Type) where
  | localSuffix
  | inheritPrefix (admittedOrigins : Ref Cid .inputDomain)

/-- Plan both sides of an intentional overlap without assuming a direct
conversion from one tool's coordinate to the other. -/
structure OverlapRequest (Cid : Type) (source target : Backend) where
  sourceStart : Ref Cid (.stop source)
  sourceEnd : Ref Cid (.stop source)
  sourceBinding : Ref Cid .binding
  targetBinding : Ref Cid .binding
  contract : Ref Cid .contract
  resume : ResumeToProbe Cid target
  claim : PrefixGoal Cid

namespace Fixture

-- String here is just a dummy CID carrier for the type tests.
def parent : RewindCheckpoint String := ⟨⟨"trace-parent"⟩, "parent", 726⟩
def child : RewindCheckpoint String := ⟨⟨"trace-child"⟩, "child", 726⟩
def site : NativeSite String := ⟨⟨"elf"⟩, 1, 24⟩
def probe : Ref String .probe := ⟨"probe"⟩

def hit (checkpoint : RewindCheckpoint String) : StopReceipt String .rewindVm where
  token := ⟨checkpoint.runId, ⟨34, 0, 1⟩⟩
  position := ⟨checkpoint⟩
  reason := .probe probe
  location := some ⟨site, ⟨"map"⟩, 0x401018⟩
  observations := ⟨"same-values"⟩

example : (hit parent).location = (hit child).location := rfl
example : hit parent ≠ hit child := by
  intro same
  have ids := congrArg (fun r : StopReceipt String .rewindVm => r.token.session) same
  exact (by decide : parent.runId ≠ child.runId) ids

def overlap : OverlapRequest String .liveGdb .rewindVm where
  sourceStart := ⟨"gdb-start"⟩
  sourceEnd := ⟨"gdb-end"⟩
  sourceBinding := ⟨"gdb-probe-binding"⟩
  targetBinding := ⟨"rewind-probe-binding"⟩
  contract := ⟨"contract"⟩
  resume := ⟨.rewind parent, probe, .forward⟩
  claim := .inheritPrefix ⟨"admitted-starts"⟩


def rrEvent : RrEvent String := ⟨⟨"rr-trace"⟩, 12⟩

def rrHit : StopReceipt String .rrReplay where
  token := ⟨"rr-session", ⟨34, 0, 3⟩⟩
  position := ⟨rrEvent, 34, 8⟩
  reason := .probe probe
  location := some ⟨site, ⟨"map"⟩, 0x401018⟩
  observations := ⟨"same-values"⟩

def rrResume : ResumeToProbe String .rrReplay := ⟨.rr rrEvent, probe, .forward⟩

def contractRef : Ref String .contract := ⟨"step-contract"⟩

def oldClaim : ConformanceClaim String :=
  ⟨contractRef, ⟨"old-model"⟩, ⟨"old-evidence"⟩⟩

def newClaim : ConformanceClaim String :=
  ⟨contractRef, ⟨"new-model"⟩, ⟨"new-evidence"⟩⟩

example : oldClaim.contract = newClaim.contract := rfl
example : oldClaim.model.cid ≠ newClaim.model.cid := by decide


#check_failure (StartPoint.rewind parent : StartPoint String .rrReplay)
#check_failure (parent : StopReceipt String .rewindVm)
#check_failure (overlap.sourceEnd : Ref String (.stop .rrReplay))
#check_failure (site.image : Ref String .contract)

end Fixture
end Handoff.Coordinates
