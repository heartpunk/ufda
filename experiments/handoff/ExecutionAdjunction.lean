module

public import RideauAyxg
public import Problem
public import Ayxg.Compatibility
public import Mathlib.Order.GaloisConnection.Basic

@[expose] public section
set_option autoImplicit false
namespace Handoff
variable {C A : Runs}

instance : SemilatticeSup (Part C) where
  le_refl _ := fun h => h
  le_trans _ _ _ h k := fun p => k (h p)
  le_antisymm := by
    rintro ⟨p, _, _⟩ ⟨q, _, _⟩ h k
    have eq : @p = @q := by
      funext x y a
      exact propext ⟨fun v => h v, fun v => k v⟩
    cases eq
    rfl
  sup := Part.join
  le_sup_left := fun _ _ => fun h => .base (.inl h)
  le_sup_right := fun _ _ => fun h => .base (.inr h)
  sup_le := fun _ _ _ l r => (Part.join_le_iff _ _ _).mpr ⟨l,r⟩

/-- The domain of an interpretation. Only endpoints must be visible.
    An arrow retains the entire original execution between them. -/
abbrev Runs.atCut (C : Runs) (V : C.State → Prop) : Runs where
  State := Cut C V
  Arr x y := C.Arr x.val y.val
  id x := C.id x.val
  seq p q := C.seq p q
  id_seq p := C.id_seq p
  seq_id p := C.seq_id p
  assoc p q r := C.assoc p q r

namespace Interpretation
variable {V : C.State → Prop} (I : Interpretation C A V)

def preimage (K : Part A) : Part (C.atCut V) where
  has {x y} p := K.has (I.arrow (x := x) (y := y) p)
  ends {x y p} h := by
    rw [I.map_id, I.map_id]
    exact K.ends h
  seq {x y z p q} h k := by
    rw [I.map_seq (x := x) (y := y) (z := z)]
    exact K.seq h k

/-- The least abstract subcategory containing every mapped execution. -/
inductive ImageOf (L : Part (C.atCut V)) :
    {a b : A.State} → A.Arr a b → Prop where
  | mapped (x y : Cut C V) (p : C.Arr x.val y.val)
      (h : L.has (x := x) (y := y) p) :
      ImageOf L (I.arrow (x := x) (y := y) p)

def image (L : Part (C.atCut V)) : Part A := Part.close (I.ImageOf L)

theorem adjunction : GaloisConnection I.image I.preimage := by
  intro L K
  constructor
  · intro h x y p hp
    exact h (.base (.mapped x y p hp))
  · intro h
    apply Part.least
    intro a b q hq
    cases hq with
    | mapped x y p hp => exact h hp

theorem image_join (L R : Part (C.atCut V)) :
    I.image (L.join R) = (I.image L).join (I.image R) :=
  I.adjunction.l_sup
end Interpretation
end Handoff

namespace Handoff
variable {C A : Runs} {L : Part C}
    {V : L.runs.State → Prop}

instance : OrderTop (Part C) where
  top := { has := fun _ => True, ends := fun _ => ⟨trivial,trivial⟩,
           seq := fun _ _ => trivial }
  le_top _ := fun _ => trivial

namespace Interpretation
variable (I : Interpretation L.runs A V)

/-- Use the actual concrete arrow together with its local reading. -/
def paired : Interpretation L.runs (C.prod A) V where
  state x := (x.val.val, I.state x)
  arrow {x y} p := (p.val, I.arrow (x := x) (y := y) p)
  map_id x := Prod.ext rfl (I.map_id x)
  map_seq {x y z} p q :=
    Prod.ext rfl (I.map_seq (x := x) (y := y) (z := z) p q)

theorem graph_eq_image : I.graph = I.paired.image ⊤ := by
  apply le_antisymm
  · apply Part.least
    intro _ _ _ h
    cases h with
    | observed x y p => exact .base (.mapped x y p trivial)
  · apply I.paired.adjunction.l_le
    intro x y p _
    exact Part.Generated.base (Pair.observed x y p)

#print axioms adjunction
#print axioms image_join
end Interpretation
end Handoff

namespace Handoff.Interpretation
variable {C A : Runs} {L : Part C}
  {V : L.runs.State → Prop}
  (I : Interpretation L.runs A V)

/-- Closure creates no additional readings inside a single slice. -/
theorem graph_iff {x y : (C.prod A).State} {p : (C.prod A).Arr x y} :
    I.graph.has p ↔ I.Pair p := by
  refine ⟨?_, fun h => .base h⟩
  intro h
  change Part.Generated I.Pair p at h
  induction h with
  | base h => exact h
  | src _ ih =>
    cases ih with
    | observed a b f =>
      have h := Pair.observed (I := I) a a (L.runs.id a.val)
      rw [I.map_id] at h
      exact h
  | dst _ ih =>
    cases ih with
    | observed a b f =>
      have h := Pair.observed (I := I) b b (L.runs.id b.val)
      rw [I.map_id] at h
      exact h
  | seq _ _ ih ik =>
    cases ih with
    | observed a b f =>
      rcases b with ⟨⟨b,hb⟩,vb⟩
      cases ik with
      | observed b' c g =>
        have h := Pair.observed (I := I) a c (L.runs.seq f g)
        erw [I.map_seq (x := a) (y := b') (z := c) f g] at h
        exact h

/-- Joining two parts of one recovered slice preserves both host and guest
    executions. Even a new crossing is a reading of the original slice. -/
theorem paired_join (D E : Part (L.runs.atCut V)) :
    I.paired.image (D.join E) = (I.paired.image D).join (I.paired.image E) ∧
    ∀ {x y} {p : (C.prod A).Arr x y},
      ((I.paired.image D).join (I.paired.image E)).has p → I.Pair p := by
  refine ⟨I.paired.image_join D E, ?_⟩
  rw [← I.paired.image_join D E]
  intro x y p h
  apply I.graph_iff.mp
  rw [I.graph_eq_image]
  exact (I.paired.adjunction.monotone_l (show D.join E ≤ ⊤ from fun _ => trivial)) h

#print axioms graph_iff
#print axioms paired_join
end Handoff.Interpretation

namespace Handoff
open Ayxg.QfAbv Compatibility
variable [FPInterpretation] {H : Ctx} (s : Mupu.Extraction H)

/-- All physical states can be junctions, even when no guest value is read there. -/
def edgePaths (P : Set s.Edge) : Part ((ayxgRuns s.residual.system.toLTS).atCut (fun _ => True)) where
  has {x y} p := (s.restrict P).IsTrace x.val p.val y.val
  ends {_ _ _} _ := ⟨.nil _, .nil _⟩
  seq {_ _ _ _ _} h k := h.append k

private theorem extendTrace {S E : Type} {m n : Ayxg.LTS S E}
    (incl : ∀ x e y, m.Tr x e y → n.Tr x e y) {x y es}
    (h : m.IsTrace x es y) : n.IsTrace x es y := by
  induction h with
  | nil => exact .nil _
  | cons e es edge _ ih => exact .cons e es (incl _ _ _ edge) ih

variable (L R : Set s.Edge)

private theorem splitTrace {x y : s.State} {es : List s.ResidualEdge}
    (h : (s.restrict (L ∪ R)).IsTrace x es y)
    (raw : s.residual.system.toLTS.IsTrace x es y) :
    ((edgePaths s L).join (edgePaths s R)).has
      (x := ⟨x, trivial⟩) (y := ⟨y, trivial⟩) ⟨es, raw⟩ := by
  induction h with
  | nil => exact .base (.inl (.nil _))
  | @cons e a b c es edge tail ih =>
    have first : s.residual.system.toLTS.Tr a e b := by
      obtain ⟨h, _⟩ := edge
      exact h
    have rest : s.residual.system.toLTS.IsTrace b es c :=
      extendTrace (by intro x l y h; obtain ⟨p, _⟩ := h; exact p) tail
    refine ((edgePaths s L).join (edgePaths s R)).seq
      (x := ⟨a, trivial⟩) (y := ⟨b, trivial⟩) (z := ⟨c, trivial⟩)
      (p := ⟨[e], Ayxg.LTS.IsTrace.singleton_iff.mpr first⟩)
      (q := ⟨es, rest⟩) ?_ (ih rest)
    rcases (s.restrict_union L R a e b).mp edge with l | r
    · exact .base (.inl (Ayxg.LTS.IsTrace.singleton_iff.mpr l))
    · exact .base (.inr (Ayxg.LTS.IsTrace.singleton_iff.mpr r))

theorem edgePaths_union :
    edgePaths s (L ∪ R) = (edgePaths s L).join (edgePaths s R) := by
  apply le_antisymm
  · intro x y p h
    exact splitTrace s L R h p.property
  · apply (Part.join_le_iff _ _ _).mpr
    constructor
    · intro x y p h
      exact extendTrace (fun a e b t => (s.restrict_union L R a e b).mpr (.inl t)) h
    · intro x y p h
      exact extendTrace (fun a e b t => (s.restrict_union L R a e b).mpr (.inr t)) h

theorem image_edgePaths_union {A : Runs}
    (I : Interpretation (ayxgRuns s.residual.system.toLTS) A (fun _ => True)) :
    I.image (edgePaths s (L ∪ R)) =
      (I.image (edgePaths s L)).join (I.image (edgePaths s R)) := by
  rw [edgePaths_union, I.image_join]

variable {contract : Fsoa.Compiler.Problem} (source : Mupu.Extraction contract.source)

/-- Read the fixed FSOA mapping only at the two ends of a physical trace. -/
def pathView (P : Part ((ayxgRuns source.residual.system.toLTS).atCut (fun _ => True)))
    (es : List source.ResidualEdge) : StageView source.State (Env contract.target) :=
  .ofReading (fun x y => ∃ h : source.residual.system.toLTS.IsTrace x es y,
    P.has (x := ⟨x, trivial⟩) (y := ⟨y, trivial⟩) ⟨es, h⟩)
    (fun x => (source.guestState (contract := contract)).Represents x.env)

theorem joined_compatible (left right : Set source.Edge)
    (cover : ∀ e : source.Edge, e ∈ left ∨ e ∈ right) (es : List source.ResidualEdge) :
    Compatible (pathView (contract := contract) source
      ((edgePaths source left).join (edgePaths source right)) es)
      (.ofReading (fun x y : source.State => source.residual.system.toLTS.IsTrace x es y)
        (fun x => (source.guestState (contract := contract)).Represents x.env)) := by
  rw [← edgePaths_union]
  have eq : (fun x y : source.State => ∃ _ : source.residual.system.toLTS.IsTrace x es y,
      (source.restrict (left ∪ right)).IsTrace x es y) =
      (fun x y => source.residual.system.toLTS.IsTrace x es y) := by
    rw [source.recombine left right cover]
    funext x y
    exact propext ⟨fun ⟨h, _⟩ => h, fun h => ⟨h, h⟩⟩
  unfold pathView edgePaths
  simp only [eq]
  exact ⟨le_rfl, le_rfl⟩

#print axioms joined_compatible

end Handoff
