module

public import Ayxg.LTS

@[expose] public section

/- Scratch only. Rideau, Zotero thesis draft 7, §§3.1–3.2 and 4.2.
   Finite execution arrows, separate from debugger commands. -/
set_option autoImplicit false

namespace Handoff

structure Runs where
  State : Type
  Arr : State → State → Type
  id : (s : State) → Arr s s
  seq : {s t u : State} → Arr s t → Arr t u → Arr s u
  id_seq : ∀ {s t} (f : Arr s t), seq (id s) f = f
  seq_id : ∀ {s t} (f : Arr s t), seq f (id t) = f
  assoc : ∀ {s t u v} (f : Arr s t) (g : Arr t u) (h : Arr u v),
    seq (seq f g) h = seq f (seq g h)

-- Full subcategory: cuts restrict objects, not the paths between them.
abbrev Cut (C : Runs) (visible : C.State → Prop) := {s : C.State // visible s}

structure Interpretation (C A : Runs) (visible : C.State → Prop) where
  state : Cut C visible → A.State
  arrow : {x y : Cut C visible} → C.Arr x.val y.val → A.Arr (state x) (state y)
  map_id : ∀ x, arrow (x := x) (y := x) (C.id x.val) = A.id (state x)
  map_seq : ∀ {x y z} (p : C.Arr x.val y.val) (q : C.Arr y.val z.val),
    arrow (x := x) (y := z) (C.seq p q) =
      A.seq (arrow (x := x) (y := y) p) (arrow (x := y) (y := z) q)

-- Converse square: given an abstract arrow, realize it from THIS concrete start.
structure Realizes {C A : Runs} {V : C.State → Prop}
    (I : Interpretation C A V) (x : Cut C V) {b : A.State}
    (f : A.Arr (I.state x) b) where
  finish : Cut C V
  path : C.Arr x.val finish.val
  endpoint : I.state finish = b
  commutes : cast (congrArg (A.Arr (I.state x)) endpoint)
    (I.arrow (x := x) (y := finish) path) = f

-- Contrast this total contract with an implementer's partial tryRealize.
abbrev Complete {C A : Runs} {V : C.State → Prop}
    (I : Interpretation C A V) :=
  (x : Cut C V) → (b : A.State) → (f : A.Arr (I.state x) b) → Realizes I x f

-- An AYXG arrow remembers its label list and has SAME full-state endpoints.
def ayxgRuns {S L : Type} (m : Ayxg.LTS S L) : Runs where
  State := S
  Arr s t := { labels : List L // m.IsTrace s labels t }
  id s := ⟨[], .nil s⟩
  seq p q := ⟨p.val ++ q.val, p.property.append q.property⟩
  id_seq f := Subtype.ext (List.nil_append f.val)
  seq_id f := Subtype.ext (List.append_nil f.val)
  assoc f g h := Subtype.ext (List.append_assoc f.val g.val h.val)

-- The semantic bridge: a single modeled labeled run explains both captures.
def Explains {S L W : Type} (m : Ayxg.LTS S L) (fits : W → S → Prop)
    (first last : W) (labels : List L) : Prop :=
  ∃ s t, fits first s ∧ m.IsTrace s labels t ∧ fits last t

inductive Host where
  | start
  | middle (hidden : Bool)
  | finish
inductive Ev where | load | adapt | step

def native : Ayxg.LTS Host Ev where
  Tr s a t := match s, a, t with
  | .start, Ev.load, .middle false => True
  | .middle true, Ev.step, .finish => True
  | _, _, _ => False

def hostView (s : Host) : Nat := match s with
  | .start => 0
  | .middle _ => 1
  | .finish => 2

theorem piecesExplain :
    Explains native (fun w s => hostView s = w) 0 1 [Ev.load] ∧
    Explains native (fun w s => hostView s = w) 1 2 [Ev.step] := by
  exact ⟨⟨.start, .middle false, rfl, .cons (s₂ := Host.middle false) Ev.load [] trivial (.nil _), rfl⟩,
    ⟨.middle true, .finish, rfl, .cons (s₂ := Host.finish) Ev.step [] trivial (.nil _), rfl⟩⟩

theorem cannotStitch :
    ¬ ∃ m, native.IsTrace .start [Ev.load] m ∧ native.IsTrace m [Ev.step] .finish := by
  rintro ⟨m, h₁, h₂⟩
  have a := Ayxg.LTS.IsTrace.singleton_iff.mp h₁
  have b := Ayxg.LTS.IsTrace.singleton_iff.mp h₂
  cases m with
  | start => exact a
  | finish => exact b
  | middle flag =>
    cases flag
    · exact b
    · exact a

-- Add an actual bridge rather than make the projected middles equal by fiat.
def bridged : Ayxg.LTS Host Ev where
  Tr s e t := native.Tr s e t ∨
    (s = .middle false ∧ e = Ev.adapt ∧ t = .middle true)

abbrev B := ayxgRuns bridged

def loadRun : B.Arr .start (.middle false) :=
  show {ls : List Ev // bridged.IsTrace .start ls (.middle false)} from
    ⟨[Ev.load], .cons (s₂ := Host.middle false) Ev.load [] (Or.inl trivial) (.nil _)⟩
def adaptRun : B.Arr (.middle false) (.middle true) :=
  show {ls : List Ev // bridged.IsTrace (.middle false) ls (.middle true)} from
    ⟨[Ev.adapt], .cons (s₂ := Host.middle true) Ev.adapt [] (Or.inr ⟨rfl, rfl, rfl⟩) (.nil _)⟩
def stepRun : B.Arr (.middle true) .finish :=
  show {ls : List Ev // bridged.IsTrace (.middle true) ls .finish} from
    ⟨[Ev.step], .cons (s₂ := Host.finish) Ev.step [] (Or.inl trivial) (.nil _)⟩


end Handoff

namespace Handoff

/-- Rideau §3.2.3. Progress is an ideal of arrows excluding identities. -/
structure Progress (C : Runs) where
  advances : {x y : C.State} → C.Arr x y → Prop
  idle : ∀ x, ¬ advances (C.id x)
  left : ∀ {x y z} (p : C.Arr x y) (q : C.Arr y z), advances p → advances (C.seq p q)
  right : ∀ {x y z} (p : C.Arr x y) (q : C.Arr y z), advances q → advances (C.seq p q)

namespace Progress
variable {C : Runs} (P : Progress C)
def still {x y : C.State} (p : C.Arr x y) : Prop := ¬ P.advances p
def done (x : C.State) : Prop := ∀ {y} (p : C.Arr x y), P.still p

theorem still_parts {x y z : C.State} (p : C.Arr x y) (q : C.Arr y z)
    (h : P.still (C.seq p q)) : P.still p ∧ P.still q :=
  ⟨fun hp => h (P.left p q hp), fun hq => h (P.right p q hq)⟩

theorem done_after {x y : C.State} (p : C.Arr x y) (h : P.done x) : P.done y :=
  fun {_} q => (P.still_parts p q (h (C.seq p q))).2

/-- Generate progress from the labels of the computation under study. -/
def onLabels {S L : Type} (m : Ayxg.LTS S L) (event : L → Prop) :
    Progress (ayxgRuns m) where
  advances p := ∃ l ∈ p.val, event l
  idle _ := by simp [ayxgRuns]
  left p q := by
    rintro ⟨l, hl, he⟩
    exact ⟨l, List.mem_append_left _ hl, he⟩
  right p q := by
    rintro ⟨l, hl, he⟩
    exact ⟨l, List.mem_append_right _ hl, he⟩

/-- In the transparent view every transition counts, including a self-loop. -/
theorem transparent_done {S L : Type} (m : Ayxg.LTS S L) (s : S) :
    (onLabels m (fun _ => True)).done s ↔ ∀ t, ¬ m.canStep s t := by
  constructor
  · rintro h t ⟨l, edge⟩
    exact h (y := t) ⟨[l], Ayxg.LTS.IsTrace.singleton_iff.mpr edge⟩ ⟨l, by simp, trivial⟩
  · rintro h t ⟨ls, run⟩
    change m.IsTrace s ls t at run
    change ¬ ∃ l ∈ ls, True
    cases run with
    | nil => simp
    | cons l _ edge _ => exact (h _ ⟨l, edge⟩).elim
end Progress

def guestProgress : Progress B :=
  Progress.onLabels bridged (fun e => e = .load ∨ e = .step)

theorem adapter_still : guestProgress.still adaptRun := by
  change ¬ ∃ l ∈ [Ev.adapt], l = Ev.load ∨ l = Ev.step
  simp

theorem wait_is_not_done : ¬ guestProgress.done (.middle false) :=
  fun h => h (B.seq adaptRun stepRun) (guestProgress.right adaptRun stepRun
    ⟨Ev.step, List.mem_cons_self, Or.inr rfl⟩)

theorem finished : guestProgress.done .finish := by
  rintro t ⟨ls, run⟩
  change bridged.IsTrace .finish ls t at run
  change ¬ ∃ l ∈ ls, l = Ev.load ∨ l = Ev.step
  cases run with
  | nil => simp
  | cons l _ edge _ => simp [bridged, native] at edge

theorem loop_advances {S L : Type} (m : Ayxg.LTS S L) {s : S} {l : L}
    (loop : m.Tr s l s) : ¬ (Progress.onLabels m (fun _ => True)).done s :=
  fun h => (Progress.transparent_done m s).mp h s ⟨l, loop⟩

end Handoff

namespace Handoff

/-- §4.2.7. The suffix starts at the interruption, not at the initial cut. -/
structure Stabilizes {C : Runs} (P : Progress C) (V : C.State → Prop) (mid : C.State) where
  finish : Cut C V
  suffix : C.Arr mid finish.val
  safe : P.still suffix

/-- The prefix witnesses reachability but is erased from the protocol input. -/
abbrev Observable {C : Runs} (P : Progress C) (V : C.State → Prop) :=
  (mid : C.State) → (∃ x : Cut C V, Nonempty (C.Arr x.val mid)) → Stabilizes P V mid

def observeAfter {C A : Runs} {V : C.State → Prop} {P : Progress C}
    (I : Interpretation C A V) (obs : Observable P V)
    (x : Cut C V) {mid : C.State} (arrived : C.Arr x.val mid) :
    A.Arr (I.state x) (I.state (obs mid ⟨x, ⟨arrived⟩⟩).finish) :=
  let fix := obs mid ⟨x, ⟨arrived⟩⟩
  I.arrow (x := x) (y := fix.finish) (C.seq arrived fix.suffix)

def boundary (s : Host) : Prop := s ≠ .middle false

def stabilize : Observable guestProgress boundary
  | .middle false, _ => ⟨⟨.middle true, by intro h; cases h⟩, adaptRun, adapter_still⟩
  | .middle true, _ => ⟨⟨.middle true, by intro h; cases h⟩, B.id _, guestProgress.idle _⟩
  | .start, _ => ⟨⟨.start, by intro h; cases h⟩, B.id _, guestProgress.idle _⟩
  | .finish, _ => ⟨⟨.finish, by intro h; cases h⟩, B.id _, guestProgress.idle _⟩

theorem continuousRun :
    bridged.IsTrace .start [Ev.load, Ev.adapt, Ev.step] .finish :=
  (B.seq (B.seq loadRun (stabilize (.middle false)
    ⟨⟨.start, by intro h; cases h⟩, ⟨loadRun⟩⟩).suffix) stepRun).property

#print axioms continuousRun
#print axioms cannotStitch
end Handoff

namespace Handoff

/-- §3.3.2. Membership of an object is membership of its identity. -/
structure Part (C : Runs) where
  has : {x y : C.State} → C.Arr x y → Prop
  ends : ∀ {x y} {p : C.Arr x y}, has p → has (C.id x) ∧ has (C.id y)
  seq : ∀ {x y z} {p : C.Arr x y} {q : C.Arr y z}, has p → has q → has (C.seq p q)

namespace Part
variable {C : Runs} (L : Part C)
def runs : Runs where
  State := Cut C (fun x => L.has (C.id x))
  Arr x y := {p : C.Arr x.val y.val // L.has p}
  id x := ⟨C.id x.val, x.property⟩
  seq p q := ⟨C.seq p.val q.val, L.seq p.property q.property⟩
  id_seq p := Subtype.ext (C.id_seq p.val)
  seq_id p := Subtype.ext (C.seq_id p.val)
  assoc p q r := Subtype.ext (C.assoc p.val q.val r.val)

def inclusion : Interpretation L.runs C (fun _ => True) where
  state x := x.val.val
  arrow p := p.val
  map_id _ := rfl
  map_seq _ _ := rfl
end Part

variable {C A : Runs} {V : C.State → Prop} {I : Interpretation C A V}

/-- Restrict both categories while retaining the ambient interpretation on every cut. -/
structure PartOf (I : Interpretation C A V) where
  concrete : Part C
  abstractPart : Part A
  maps : ∀ {x y : Cut C V} {p : C.Arr x.val y.val}, concrete.has p →
    abstractPart.has (I.arrow (x := x) (y := y) p)

namespace PartOf
variable (D : PartOf I)
abbrev visible (s : D.concrete.runs.State) := V s.val
def liftCut (x : Cut D.concrete.runs D.visible) : Cut C V := ⟨x.val.val, x.property⟩

def restrict : Interpretation D.concrete.runs D.abstractPart.runs D.visible where
  state x := ⟨I.state (D.liftCut x), by
    change D.abstractPart.has (A.id (I.state (D.liftCut x)))
    rw [← I.map_id (D.liftCut x)]
    exact D.maps (x := D.liftCut x) (y := D.liftCut x) x.val.property⟩
  arrow {x y} p := ⟨I.arrow (x := D.liftCut x) (y := D.liftCut y) p.val,
    D.maps (x := D.liftCut x) (y := D.liftCut y) p.property⟩
  map_id x := Subtype.ext (I.map_id (D.liftCut x))
  map_seq {x y z} p q := Subtype.ext (I.map_seq
    (x := D.liftCut x) (y := D.liftCut y) (z := D.liftCut z) p.val q.val)
end PartOf
end Handoff

namespace Handoff
namespace Part
variable {C : Runs}

/-- Finite derivations of subcategory closure. -/
inductive Generated (seed : {x y : C.State} → C.Arr x y → Prop) :
    {x y : C.State} → C.Arr x y → Prop where
  | base {x y} {p : C.Arr x y} : seed p → Generated seed p
  | src {x y} {p : C.Arr x y} : Generated seed p → Generated seed (C.id x)
  | dst {x y} {p : C.Arr x y} : Generated seed p → Generated seed (C.id y)
  | seq {x y z} {p : C.Arr x y} {q : C.Arr y z} :
      Generated seed p → Generated seed q → Generated seed (C.seq p q)

def close (seed : {x y : C.State} → C.Arr x y → Prop) : Part C where
  has := Generated seed
  ends {_ _ _} h := ⟨.src h, .dst h⟩
  seq := Generated.seq

instance : LE (Part C) where
  le L R := ∀ {x y} {p : C.Arr x y}, L.has p → R.has p

theorem least {seed : {x y : C.State} → C.Arr x y → Prop} {K : Part C}
    (h : ∀ {x y} {p : C.Arr x y}, seed p → K.has p) : close seed ≤ K := by
  intro x y p hp
  change Generated seed p at hp
  induction hp with
  | base a => exact h a
  | src _ a => exact (K.ends a).1
  | dst _ a => exact (K.ends a).2
  | seq _ _ a b => exact K.seq a b

def join (L R : Part C) : Part C := close (fun p => L.has p ∨ R.has p)

theorem join_le_iff (L R K : Part C) : L.join R ≤ K ↔ L ≤ K ∧ R ≤ K := by
  constructor
  · intro h
    exact ⟨fun a => h (.base (.inl a)), fun b => h (.base (.inr b))⟩
  · exact fun ⟨l,r⟩ => least (fun h => Or.elim h (fun a => l a) (fun b => r b))

def overlap (L R : Part C) : Part C where
  has p := L.has p ∧ R.has p
  ends {_ _ _} h := ⟨⟨(L.ends h.1).1, (R.ends h.2).1⟩, ⟨(L.ends h.1).2, (R.ends h.2).2⟩⟩
  seq {_ _ _ _ _} a b := ⟨L.seq a.1 b.1, R.seq a.2 b.2⟩
end Part

namespace PartOf
variable {C A : Runs} {V : C.State → Prop} {I : Interpretation C A V}
instance : LE (PartOf I) where
  le L R := L.concrete ≤ R.concrete ∧ L.abstractPart ≤ R.abstractPart

theorem refl (L : PartOf I) : L ≤ L := ⟨fun h => h, fun h => h⟩
theorem trans {L R K : PartOf I} (a : L ≤ R) (b : R ≤ K) : L ≤ K :=
  ⟨fun h => b.1 (a.1 h), fun h => b.2 (a.2 h)⟩

variable (L R : PartOf I)
def overlap : PartOf I where
  concrete := L.concrete.overlap R.concrete
  abstractPart := L.abstractPart.overlap R.abstractPart
  maps {x y _} h := ⟨L.maps (x := x) (y := y) h.1, R.maps (x := x) (y := y) h.2⟩

def combined : Part C := L.concrete.join R.concrete

/-- A new composite may cross an invisible intermediate point. Its image
    need not be a composite of images of the constituent arrows. -/
inductive ImageSeed : {a b : A.State} → A.Arr a b → Prop where
  | left {a b} {f : A.Arr a b} : L.abstractPart.has f → ImageSeed f
  | right {a b} {f : A.Arr a b} : R.abstractPart.has f → ImageSeed f
  | image (x y : Cut C V) {p : C.Arr x.val y.val} : (combined L R).has p →
      ImageSeed (I.arrow (x := x) (y := y) p)

def selection : PartOf I where
  concrete := combined L R
  abstractPart := Part.close (ImageSeed L R)
  maps {x y _} h := .base (.image x y h)

theorem leastSelection (K : PartOf I) (l : L ≤ K) (r : R ≤ K) : selection L R ≤ K := by
  have c : combined L R ≤ K.concrete :=
    Part.least (fun h => Or.elim h (fun a => l.1 a) (fun b => r.1 b))
  refine ⟨c, Part.least ?_⟩
  intro a b f hf
  cases hf with
  | left h => exact l.2 h
  | right h => exact r.2 h
  | image x y h => exact K.maps (x := x) (y := y) (c h)

/-- Pushout of the overlap in the thin category of inclusions into I.
    All parallel maps agree by proof irrelevance. -/
theorem pushout :
    overlap L R ≤ L ∧ overlap L R ≤ R ∧
    L ≤ selection L R ∧ R ≤ selection L R ∧
    ∀ K : PartOf I, L ≤ K → R ≤ K → selection L R ≤ K := by
  exact ⟨⟨fun h => h.1, fun h => h.1⟩, ⟨fun h => h.2, fun h => h.2⟩,
    ⟨fun h => .base (.inl h), fun h => .base (.left h)⟩,
    ⟨fun h => .base (.inr h), fun h => .base (.right h)⟩,
    fun K l r => leastSelection L R K l r⟩
end PartOf
end Handoff

namespace Handoff
def transparent (C : Runs) : Interpretation C C (fun _ => True) where
  state x := x.val
  arrow p := p
  map_id _ := rfl
  map_seq _ _ := rfl

def byLabel (ok : Ev → Prop) : PartOf (transparent B) :=
  let part : Part B := {
    has := fun p => ∀ l ∈ p.val, ok l
    ends := by intros; simp [B, ayxgRuns]
    seq := by
      intro x y z p q hp hq l h
      exact (List.mem_append.mp h).elim (hp l) (hq l) }
  ⟨part, part, fun h => h⟩

/-- UFDA example. Every completed trace must cross the unique bridge. -/
theorem bridge_on_every_run {ls : List Ev}
    (run : bridged.IsTrace .start ls .finish) : Ev.adapt ∈ ls := by
  cases run with
  | @cons l _ mid _ tail first rest =>
    have mid_eq : mid = Host.middle false := by
      cases l <;> cases mid <;> simp [bridged, native] at first ⊢ <;>
        rename_i flag <;> cases flag <;> simp_all
    subst mid
    cases rest with
    | @cons e _ next _ more second _ =>
      have eq : e = Ev.adapt := by
        rcases second with impossible | h
        · cases e <;> cases next <;> exact False.elim impossible
        · exact h.2.1
      subst e
      exact List.mem_cons_of_mem _ List.mem_cons_self

/-- The selected parts admit no complete run, though the ambient model does. -/
theorem switch_required :
    let L := byLabel (· = .load)
    let R := byLabel (· = .step)
    let S := L.selection R
    S.concrete.has loadRun ∧ S.concrete.has stepRun ∧
    ¬ S.concrete.has adaptRun ∧
    (∀ p : B.Arr .start .finish, ¬ S.concrete.has p) ∧
    bridged.IsTrace .start [Ev.load, Ev.adapt, Ev.step] .finish := by
  intro L R S
  have both := L.pushout R
  refine ⟨both.2.2.1.1 ?_, both.2.2.2.1.1 ?_, ?_⟩
  · change ∀ l ∈ [Ev.load], l = Ev.load
    simp
  · change ∀ l ∈ [Ev.step], l = Ev.step
    simp
  · let K := byLabel (· ≠ .adapt)
    have l : L ≤ K := by
      constructor <;> intro x y p h e he eq <;> cases (h e he).symm.trans eq
    have r : R ≤ K := by
      constructor <;> intro x y p h e he eq <;> cases (h e he).symm.trans eq
    have excludes : S.concrete ≤ K.concrete := (L.leastSelection R K l r).1
    exact ⟨fun h => excludes h Ev.adapt List.mem_cons_self rfl,
      fun p h => excludes h Ev.adapt (bridge_on_every_run p.property) rfl,
      continuousRun⟩
#print axioms PartOf.pushout
#print axioms switch_required
end Handoff

namespace Handoff
variable {C A D : Runs} {V : C.State → Prop} {W : A.State → Prop}

/-- §4.2.4 fixes both representatives, unlike Complete. -/
abbrev Full (I : Interpretation C A V) :=
  (x y : Cut C V) → (f : A.Arr (I.state x) (I.state y)) →
    {p : C.Arr x.val y.val // I.arrow (x := x) (y := y) p = f}

namespace Interpretation
variable (I : Interpretation C A V) (J : Interpretation A D W)
def both (W : A.State → Prop) (s : C.State) : Prop :=
  ∃ h : V s, W (I.state ⟨s,h⟩)

abbrev inner (x : Cut C (I.both W)) : Cut C V :=
  ⟨x.val, x.property.elim fun h _ => h⟩
abbrev outer (x : Cut C (I.both W)) : Cut A W :=
  ⟨I.state (I.inner x), x.property.elim fun _ w => w⟩

def comp : Interpretation C D (I.both W) where
  state x := J.state (I.outer x)
  arrow {x y} p := J.arrow (x := I.outer x) (y := I.outer y)
    (I.arrow (x := I.inner x) (y := I.inner y) p)
  map_id x := by rw [I.map_id (I.inner x)]; exact J.map_id (I.outer x)
  map_seq {x y z} p q := by
    rw [I.map_seq (x := I.inner x) (y := I.inner y) (z := I.inner z)]
    exact J.map_seq (x := I.outer x) (y := I.outer y) (z := I.outer z) _ _

def compFull (i : Full I) (j : Full J) : Full (I.comp J) := by
  intro x y f
  obtain ⟨g, hg⟩ := j (I.outer x) (I.outer y) f
  obtain ⟨p, hp⟩ := i (I.inner x) (I.inner y) g
  exact ⟨p, congrArg (fun a => J.arrow (x := I.outer x) (y := I.outer y) a) hp |>.trans hg⟩

def compComplete (i : Complete I) (j : Complete J) : Complete (I.comp J) := by
  intro x d f
  obtain ⟨⟨b, wb⟩, g, endJ, hj⟩ := j (I.outer x) d f
  obtain ⟨z, p, endI, hi⟩ := i (I.inner x) b g
  cases endI
  change I.arrow (x := I.inner x) (y := z) p = g at hi
  cases hi
  exact ⟨⟨z.val, z.property, wb⟩, p, endJ, hj⟩
end Interpretation
#print axioms Interpretation.compComplete
#print axioms Interpretation.compFull
#print axioms PartOf.restrict
#print axioms Progress.transparent_done
end Handoff

namespace Handoff

/-- Keep both executions. A join must match both intermediate states. -/
def Runs.prod (C A : Runs) : Runs where
  State := C.State × A.State
  Arr x y := C.Arr x.1 y.1 × A.Arr x.2 y.2
  id x := (C.id x.1, A.id x.2)
  seq p q := (C.seq p.1 q.1, A.seq p.2 q.2)
  id_seq p := Prod.ext (C.id_seq p.1) (A.id_seq p.2)
  seq_id p := Prod.ext (C.seq_id p.1) (A.seq_id p.2)
  assoc p q r := Prod.ext (C.assoc p.1 q.1 r.1) (A.assoc p.2 q.2 r.2)

variable {C A : Runs} {L : Part C}
  {V : L.runs.State → Prop}

namespace Interpretation
/-- Each local interpretation contributes exactly its observed pairs. -/
inductive Pair (I : Interpretation L.runs A V) :
    {x y : (C.prod A).State} → (C.prod A).Arr x y → Prop where
  | observed (x y : Cut L.runs V) (p : L.runs.Arr x.val y.val) :
      Pair I (x := (x.val.val, I.state x)) (y := (y.val.val, I.state y))
        (p.val, I.arrow (x := x) (y := y) p)

variable (I : Interpretation L.runs A V)

def graph : Part (C.prod A) := Part.close (Pair I)

end Interpretation
end Handoff
