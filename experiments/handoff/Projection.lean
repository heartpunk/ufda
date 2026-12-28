module

public import Problem
public import Reference.Projector

@[expose] public section
set_option autoImplicit false
set_option linter.concreteInstances false

namespace Handoff
open Ayxg.QfAbv Ayxg.LTS.QfAbv Wruh.FreshExtraction Futamura.Sketch Futamura.Reference

variable [FPInterpretation] {H I : Ctx} {B C E Effect Result : Type}
  (a : Adapter B E H) (binary : B) (fixed : C)
  (init : C → StateUpdate I H) (obs : Observations H E Effect Result)

-- WRUH adds provenance to the edges. Both projections observe the original label.
def extractedObservations : Observations H (TaggedSuccessor E H) Effect Result where
  effect s e t := obs.effect s e.edge t
  result := obs.result

def bindingSpec :
    ProjectionSpec C E (TaggedSuccessor E H) H H I :=
  ⟨Effect, Result, init, obs, extractedObservations obs⟩

theorem binding_correct (code : C) (m : System H (TaggedSuccessor E H)) :
    ProjectionCorrect (extractionSpec (bindingSpec init obs)) code m ⟨m, init code⟩ Eq := by
  constructor
  · intro v; rfl
  · rintro s _ rfl value
    exact ⟨fun h => ⟨s, .refl _, h⟩, fun h => ⟨s, .refl _, h⟩⟩
  · constructor
    · rintro _ _ rfl _ t step
      exact ⟨t, Ayxg.LTS.weakStep_single step, rfl⟩
    · rintro _ _ rfl _ t step
      exact ⟨t, Ayxg.LTS.weakStep_single step, rfl⟩
    · rintro _ _ rfl
      exact Iff.rfl

/-- Bind the static input in the initializer and keep every extracted edge. -/
def bindingOnly : Mupu.Extraction H where
  Binary := B
  Fixed := C
  SourceEdge := E
  ResidualEdge := TaggedSuccessor E H
  residualContext := H
  inputContext := I
  adapter := a
  binary := binary
  projection := bindingSpec init obs
  projector := ⟨fun code m => ⟨m, init code⟩, fun code m => ⟨Eq, binding_correct init obs code m⟩⟩
  fixed := fixed
  original := fun x => .var x
  embed := id
  restore := Fsoa.SymbolicView.eval_vars
  correspondence := by
    refine ⟨Eq, binding_correct init obs fixed (extract a binary), ?_⟩
    intro s r h
    cases h
    exact Fsoa.SymbolicView.eval_vars _

def dropTag (budget : Nat) : Fsoa.SymbolicView (ResidualCtx budget H) H :=
  fun v => .var (.there v)

theorem eval_dropTag {budget : Nat} (r : Env (ResidualCtx budget H)) :
    Subst.eval (dropTag budget) r = eraseEnv r := by
  cases r
  apply Fsoa.SymbolicView.env_ext
  intro sort v
  rw [Subst.eval_lookup]
  rfl

/-- The same extraction with UTEM's proved reference implementation. -/
def reference (budget : Nat) (cells : Tracked H) : Mupu.Extraction H where
  Binary := B
  Fixed := C
  SourceEdge := E
  ResidualEdge := CompiledEdge budget H (TaggedSuccessor E H)
  residualContext := ResidualCtx budget H
  inputContext := I
  adapter := a
  binary := binary
  projection := ⟨Effect, Result, init, obs, liftedObservations (extractedObservations obs)⟩
  projector := referenceProjector budget cells init (extractedObservations obs)
  fixed := fixed
  original := dropTag budget
  embed := tagged (entryIndex budget)
  restore s := (eval_dropTag (tagged (entryIndex budget) s)).trans (eraseEnv_tagged _ s)
  correspondence := by
    refine ⟨StateRel (buildContexts budget cells (extract a binary) (init fixed)),
      project_correct_viewRel budget cells init (extractedObservations obs) fixed (extract a binary), ?_⟩
    intro s r h
    exact (eval_dropTag r.env).trans (congrArg Config.env h.erase)

section
variable (p : Fsoa.Compiler.Problem) (host : Adapter B E p.source)
    (entry : C → StateUpdate I p.source) (o : Observations p.source E Effect Result)

/-- Compare the two actual residual initializers on the same dynamic input.
The reference case uses the minimum context budget and tracks no cells.
No guest state is presumed to exist at initialization. -/
theorem same_initial_reading (v : Env I) (g : Env p.target) :
    let plain := bindingOnly host binary fixed entry o
    let ref := reference host binary fixed entry o 0 []
    ((plain.guestState (contract := p)).Represents (plain.residual.entry.eval v) g ↔
      p.Boundary ((entry fixed).eval v) g) ∧
    ((ref.guestState (contract := p)).Represents (ref.residual.entry.eval v) g ↔
      p.Boundary ((entry fixed).eval v) g) := by
  intro plain ref
  constructor
  · rw [plain.represents_iff (contract := p)]
    exact iff_of_eq (congrArg (fun x => p.Boundary x g) (Fsoa.SymbolicView.eval_vars ((entry fixed).eval v)))
  · rw [ref.represents_iff (contract := p)]
    change p.Boundary (Subst.eval (dropTag 0) ((taggedEntry 0 (entry fixed)).eval v)) g ↔ _
    rw [eval_dropTag, taggedEntry_eval, eraseEnv_tagged]

end
end Handoff
