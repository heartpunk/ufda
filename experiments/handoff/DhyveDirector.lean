module

public import Ayxg.LTS

@[expose] public section

set_option autoImplicit false

namespace Handoff.Director

/-- A stop is scoped to a session. The sequence identifies the stop;
the branch count is a different coordinate used for run targets. -/
structure Stop where
  seq : Nat
  branchCount : Option Nat
  probe : Option Nat

/-- Single targets in the successful-run subset of `ResumeSession`. -/
inductive Until where
  | nextStop
  | branchCount (count : Nat)
  | probe (id : Nat)

def Until.after (target : Until) (stop : Stop) : Prop :=
  match target with
  | .branchCount count => ∃ n, stop.branchCount = some n ∧ n < count
  | .nextStop | .probe _ => True

def Until.reached (target : Until) (stop : Stop) : Prop :=
  match target with
  | .nextStop => True
  | .branchCount count => stop.branchCount = some count
  | .probe id => stop.probe = some id

def matchesStop (expected : Option Nat) (actual : Stop) : Prop :=
  match expected with
  | none => True
  | some seq => seq = actual.seq

/-- A paused state here represents a live runtime, not a persisted status
row. A running state's machine value is the state when it was resumed. -/
inductive Session (S : Type) where
  | created (id : Nat) (initial : S)
  | running (id : Nat) (fromState : S) (target : Until)
  | paused (id : Nat) (machine : S) (stop : Stop)

structure Snapshot (S : Type) where
  parent : Nat
  machine : S
  stop : Stop

def capture {S : Type} (parent : Nat) (machine : S) (stop : Stop) :
    Snapshot S := ⟨parent, machine, stop⟩

/-- Forking allocates a created session from the saved image. It does not
resume the parent or start a second live runtime. The caller supplies a
fresh session ID; the global allocation table is outside this sketch. -/
def fork {S : Type} (newId : Nat) (saved : Snapshot S) : Session S :=
  .created newId saved.machine

structure Backend (S Event Address Value : Type) where
  machine : Ayxg.LTS S Event
  read : S → Address → Option Value
  write : S → Address → Value → Option S

/-- Successful request/response labels plus a stop event from execution.
Reads return a value and snapshots return a saved image on the label. -/
inductive Message (S Event Address Value : Type) where
  | start
  | resume (expectedStopSeq : Option Nat) (target : Until)
  | stopped (events : List Event) (reported : Stop)
  | inspect (address : Address) (result : Value)
  | mutate (address : Address) (value : Value)
  | snapshot (saved : Snapshot S)

inductive Step {S Event Address Value : Type} (b : Backend S Event Address Value) :
    Session S → Message S Event Address Value → Session S → Prop where
  | start {id : Nat} {s : S} :
      Step b (.created id s) .start (.running id s .nextStop)
  | resume {id : Nat} {s : S} {atStop : Stop} {expected : Option Nat} {target : Until} :
      matchesStop expected atStop → target.after atStop →
      Step b (.paused id s atStop) (.resume expected target) (.running id s target)
  | stopped {id : Nat} {s t : S} {target : Until} {events : List Event} {reported : Stop} :
      b.machine.IsTrace s events t → target.reached reported →
      Step b (.running id s target) (.stopped events reported) (.paused id t reported)
  | inspect {id : Nat} {s : S} {atStop : Stop} {address : Address} {value : Value} :
      b.read s address = some value →
      Step b (.paused id s atStop) (.inspect address value) (.paused id s atStop)
  | mutate {id : Nat} {s t : S} {atStop : Stop} {address : Address} {value : Value} :
      b.write s address value = some t →
      Step b (.paused id s atStop) (.mutate address value) (.paused id t atStop)
  | snapshot {id : Nat} {s : S} {atStop : Stop} :
      Step b (.paused id s atStop) (.snapshot (capture id s atStop)) (.paused id s atStop)

def protocol {S Event Address Value : Type} (b : Backend S Event Address Value) :
    Ayxg.LTS (Session S) (Message S Event Address Value) where
  Tr := Step b

theorem staleCannotResume {S Event Address Value : Type}
    {b : Backend S Event Address Value} {id expected : Nat} {s : S}
    {atStop : Stop} {target : Until} {next : Session S}
    (stale : expected ≠ atStop.seq) :
    ¬ (protocol b).Tr (.paused id s atStop) (.resume (some expected) target) next := by
  intro h
  cases h with
  | resume current _ => exact stale current

theorem noSnapshotWhileRunning {S Event Address Value : Type}
    {b : Backend S Event Address Value} {id : Nat} {s : S} {target : Until}
    {image : Snapshot S} {next : Session S} :
    ¬ (protocol b).Tr (.running id s target) (.snapshot image) next := by
  intro h
  cases h

theorem stopHasMachineWitness {S Event Address Value : Type}
    {b : Backend S Event Address Value} {id : Nat} {s t : S} {target : Until}
    {events : List Event} {reported : Stop}
    (h : (protocol b).Tr (.running id s target) (.stopped events reported)
      (.paused id t reported)) : b.machine.IsTrace s events t := by
  cases h with
  | stopped trace _ => exact trace

namespace Counter

def backend : Backend Nat Unit Unit Nat where
  machine := ⟨fun before _ after => after = before + 1⟩
  read := fun n _ => some n
  write := fun _ _ value => some value

def origin : Stop := ⟨7, some 10, none⟩
def later : Stop := ⟨1, some 11, some 3⟩
def image : Snapshot Nat := capture 1 3 origin

/-- One child runs and is edited. The snapshot and the sibling start
remain at the saved value. This is not a simultaneous multi-VM test. -/
theorem editOneFork :
    (protocol backend).IsTrace (fork 2 image)
      [.start, .stopped [()] later, .mutate () 9, .inspect () 9]
      (.paused 2 9 later) := by
  have tick : backend.machine.IsTrace 3 [()] 4 :=
    Ayxg.LTS.IsTrace.singleton_iff.2 rfl
  exact .cons _ _ Step.start
    (.cons _ _ (Step.stopped tick trivial)
      (.cons _ _ (Step.mutate rfl)
        (.cons _ _ (Step.inspect rfl) (.nil _))))

theorem siblingStillStartsFromSnapshot :
    fork 3 image = .created 3 3 := rfl

theorem futureBranchTargetAllowed :
    (protocol backend).Tr (.paused 1 3 origin) (.resume (some 7) (.branchCount 12))
      (.running 1 3 (.branchCount 12)) :=
  Step.resume rfl ⟨10, rfl, by decide⟩

theorem pastBranchTargetRejected :
    ¬ (protocol backend).Tr (.paused 1 3 origin) (.resume none (.branchCount 9))
      (.running 1 3 (.branchCount 9)) := by
  intro h
  cases h with
  | resume _ future =>
    obtain ⟨n, hn, hnlt⟩ := future
    have heq : 10 = n := Option.some.inj hn
    subst n
    exact (by decide : ¬ 10 < 9) hnlt

end Counter

end Handoff.Director
