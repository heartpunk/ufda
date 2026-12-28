import QemuMupuReceipt
import Reference.NativeCar
import FirstFutamura
import Lean
import Fsoa.Compiler
import Std.Tactic.BVDecide
import Ayxg.QfAbv.ByteMemory
import Fsoa.Fild.GuestState
import Fsoa.Fild.SymbolicProjection
import Fsoa.SymbolicRelation

/-! QEMU state mapping, parameterized by the measured layout. -/
namespace QemuStepFsoa
open Ayxg.QfAbv Ayxg.LTS.QfAbv Fsoa Fsoa.Fild
open QemuMupuReceipt (CaptureLayout)

set_option maxRecDepth 8192
set_option maxHeartbeats 3000000

abbrev B (S : Ctx) := Expr S (.bv 64)
abbrev M (S : Ctx) := Expr S (.array 64 8)
abbrev Guest := GuestState.Target
abbrev Cpu := GuestRegisters.Target ++ (GuestDirect.Target ++ (GuestControl.Target ++
  (GuestFlags.Target ++ (GuestCr8.Target ++ X87))))

structure Host (S : Ctx) where
  pc : B S
  memory : M S
  env : B S
  inInvocation : Expr S .bool
  /-- Invariants of the loaded model not expressible from an observed stop. -/
  modelValid : Constraints S

private def read (extra : Nat) (m : M S) (p : B S) := ByteMemory.loadLE extra m p
private def add (x y : B S) : B S := .bvBin .add 64 x y
private def plus (x : B S) (n : Nat) : B S := add x (.bvLit 64 n)
private def sub (x : B S) (n : Nat) : B S := .bvBin .sub 64 x (.bvLit 64 n)
private def eq (x y : B S) : Expr S .bool := .eqBv 64 x y
private def nz (x : B S) : Expr S .bool := .boolNot (eq x (.bvLit 64 0))
private def every (xs : List (Expr S .bool)) : Expr S .bool := xs.foldr .boolAnd (.boolLit true)
private def atPC (h : Host S) (pc : Nat) : Expr S .bool := eq h.pc (.bvLit 64 pc)

/-- The extracted x86-64 host model's register and byte-memory context. -/
abbrev Native := SourceData.Host

def nativeHost (env : B Native) (inInvocation : Expr Native .bool)
    (valid : Constraints Native) : Host Native :=
  ⟨.var (slot[17]), .var (slot[90]), env, inInvocation, valid⟩

private abbrev Range := Nat × Nat × Nat × Nat
variable [layout : CaptureLayout]

/-- Both alias windows end at their respective 1 MiB and 4 GiB boundaries. -/
private def biosDelta : Nat := 2^32 - 2^20
private def biosLast : Nat := 2^20 - 1

private def ranges : List Range := layout.ranges

private def inRange (guest : B S) (r : Range) : Expr S .bool :=
  .boolAnd (.bvUle 64 (.bvLit 64 r.2.1) guest)
    (.bvUle 64 guest (.bvLit 64 (r.2.1 + r.2.2.1 - 1)))

private def flat (m : M S) : B S := read 7 m (.bvLit 64 (layout.addressSpace + layout.off_as_map))
private def table (m : M S) : B S := read 7 m (plus (flat m) layout.off_view_ranges)
private def row (m : M S) (i : Nat) : B S := plus (table m) (i * layout.rangeBytes)
private def regionAt (m : M S) (r : Range) : B S := read 7 m (plus (row m r.1) layout.off_range_mr)
private def block (m : M S) (mr : B S) : B S := read 7 m (plus mr layout.off_mr_block)

private def covered (rs : List Range) (addr : B S) : Expr S .bool :=
  rs.foldr (fun r rest => .boolOr (inRange addr r) rest) (.boolLit false)

private def hostAddress (m : M S) (addr : B S) (r : Range) : B S :=
  let bytes := read 7 m (plus (block m (regionAt m r)) layout.off_block_host)
  add (plus bytes r.2.2.2) (sub addr r.2.1)

private def readGuestFrom (rs : List Range) (m : M S) (addr : B S) : Expr S (.bv 8) :=
  rs.foldr (fun r rest =>
    .ite (inRange addr r) (.select 64 8 m (hostAddress m addr r)) rest) (.bvLit 8 0)

/-- The low BIOS window is another view of the matching high window. -/
def canonicalGuestAddress (a : BitVec 64) : BitVec 64 :=
  if (BitVec.ule (BitVec.ofNat 64 layout.biosLowRow.2.1) a &&
      BitVec.ule a (BitVec.ofNat 64 biosLast))
  then a + BitVec.ofNat 64 biosDelta
  else a

theorem canonicalGuestAddress_idem (a : BitVec 64) :
    canonicalGuestAddress (canonicalGuestAddress a) = canonicalGuestAddress a := by
  unfold canonicalGuestAddress
  generalize (BitVec.ofNat 64 layout.biosLowRow.2.1) = low
  unfold biosDelta biosLast
  bv_decide

private def canonicalAddressExpr (a : B S) : B S :=
  .ite (.boolAnd (.bvUle 64 (.bvLit 64 layout.biosLowRow.2.1) a) (.bvUle 64 a (.bvLit 64 biosLast)))
    (plus a biosDelta) a

private theorem evalCanonicalAddress [FPInterpretation] (a : B S) (s : Env S) :
    Eval.eval s (canonicalAddressExpr a) = canonicalGuestAddress (Eval.eval s a) := by rfl

private abbrev RamArgs : Ctx := [⟨"address", .bv 64⟩, ⟨"host_mem", .array 64 8⟩]
private def ramBody (rs : List Range) : Expr RamArgs (.bv 8) :=
  readGuestFrom rs (.var (.there .here)) (.var .here)

private def readGuest (m : M S) (addr : B S) : Expr S (.bv 8) :=
  (ramBody ranges).subst (view![canonicalAddressExpr addr, m])

private def ramValue [FPInterpretation] (m : Mem 64 8) : Mem 64 8 :=
  Mem.ofFn fun a => Eval.eval (.cons (canonicalGuestAddress a) (.cons m .nil)) (ramBody ranges)

private theorem eval_readGuest [FPInterpretation] (m : M S) (a : B S) (env : Env S) :
    Eval.eval env (readGuest m a) = ramValue (Eval.eval env m) (Eval.eval env a) := by
  unfold readGuest ramValue
  rw [Mem.read_ofFn, Expr.eval_subst]
  change Eval.eval (.cons (Eval.eval env (canonicalAddressExpr a)) (.cons (Eval.eval env m) .nil))
    (ramBody ranges) = _
  rw [evalCanonicalAddress]

private def ramLayoutValid (m : M S) : Expr S .bool :=
  every ([nz (flat m), nz (table m),
          eq (block m (regionAt m (layout.biosLowRow : Range)))
             (block m (regionAt m (layout.biosHighRow : Range))),
          .eqBv 32 (read 3 m (plus (flat m) layout.off_view_count)) (.bvLit 32 layout.rangeCount)] ++
    ranges.flatMap fun r =>
      let p := row m r.1
      let mr := regionAt m r
      let b := block m mr
      [eq (read 7 m (plus p layout.off_range_start)) (.bvLit 64 r.2.1),
       eq (read 7 m (plus p layout.off_range_size)) (.bvLit 64 r.2.2.1),
       eq (read 7 m (plus p layout.off_range_offset)) (.bvLit 64 r.2.2.2),
       eq (read 7 m (plus p layout.off_range_startHi)) (.bvLit 64 0),
       eq (read 7 m (plus p layout.off_range_sizeHi)) (.bvLit 64 0),
       nz mr, .eqBv 8 (read 0 m (plus mr layout.off_mr_ram)) (.bvLit 8 1), nz b,
       nz (read 7 m (plus b layout.off_block_host)),
       .bvUle 64 (.bvLit 64 (r.2.2.1 + r.2.2.2)) (read 7 m (plus b layout.off_block_length))])

private def flagSource (h : Host S) : SymbolicView S GuestFlags.Source :=
  view![read 7 h.memory (plus h.env layout.off_eflags), read 7 h.memory (plus h.env layout.off_cc_dst), read 7 h.memory (plus h.env layout.off_cc_src), read 7 h.memory (plus h.env layout.off_cc_src2), read 3 h.memory (plus h.env layout.off_cc_op)]

private def controlSource (h : Host S) : SymbolicView S GuestControl.Source :=
  view![read 7 h.memory (plus h.env layout.off_eflags), read 3 h.memory (plus h.env layout.off_df), read 3 h.memory (plus h.env layout.off_mxcsr)]

private def apic (h : Host S) : B S := read 7 h.memory (plus h.env layout.off_cpu_apic)
private def vapic (h : Host S) : B S := read 7 h.memory (plus (apic h) layout.off_apic_vapic)

private def apicSource (h : Host S) : SymbolicView S GuestCr8.Source :=
  let flags := read 3 h.memory (plus h.env layout.off_hflags2)
  let ctl := read 3 h.memory (plus h.env layout.off_int_ctl)
  let active := .boolAnd (nz (apic h))
    (.eqBv 32 (.bvBin .and 32 flags (.bvLit 32 8)) (.bvLit 32 0))
  let enabled := .boolAnd active (nz (vapic h))
  view![flags, ctl, active, enabled,
    .ite (.boolAnd active (.boolNot (nz (vapic h))))
      (read 0 h.memory (plus (apic h) layout.off_apic_tpr)) (.bvLit 8 0),
    .ite enabled (readGuest h.memory (plus (vapic h) layout.off_vapic_tpr)) (.bvLit 8 0)]

private def x87 (h : Host S) : SymbolicView S X87 := view![.concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_0_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_0_d_low)),
    .concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_1_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_1_d_low)),
    .concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_2_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_2_d_low)),
    .concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_3_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_3_d_low)),
    .concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_4_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_4_d_low)),
    .concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_5_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_5_d_low)),
    .concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_6_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_6_d_low)),
    .concat 16 64 (read 1 h.memory (plus h.env layout.off_fpregs_7_d_high)) (read 7 h.memory (plus h.env layout.off_fpregs_7_d_low)),
    read 3 h.memory (plus h.env layout.off_fpstt),
    read 7 h.memory (plus h.env layout.off_fptags),
    read 1 h.memory (plus h.env layout.off_fpus),
    read 1 h.memory (plus h.env layout.off_fpuc),
    read 1 h.memory (plus h.env layout.off_fpop),
    read 1 h.memory (plus h.env layout.off_fpcs),
    read 1 h.memory (plus h.env layout.off_fpds),
    read 7 h.memory (plus h.env layout.off_fpip),
    read 7 h.memory (plus h.env layout.off_fpdp)]

private def gprs (h : Host S) : SymbolicView S GuestRegisters.Target := view![read 7 h.memory (plus h.env layout.off_regs_0),
    read 7 h.memory (plus h.env layout.off_regs_1),
    read 7 h.memory (plus h.env layout.off_regs_2),
    read 7 h.memory (plus h.env layout.off_regs_3),
    read 7 h.memory (plus h.env layout.off_regs_4),
    read 7 h.memory (plus h.env layout.off_regs_5),
    read 7 h.memory (plus h.env layout.off_regs_6),
    read 7 h.memory (plus h.env layout.off_regs_7),
    read 7 h.memory (plus h.env layout.off_regs_8),
    read 7 h.memory (plus h.env layout.off_regs_9),
    read 7 h.memory (plus h.env layout.off_regs_10),
    read 7 h.memory (plus h.env layout.off_regs_11),
    read 7 h.memory (plus h.env layout.off_regs_12),
    read 7 h.memory (plus h.env layout.off_regs_13),
    read 7 h.memory (plus h.env layout.off_regs_14),
    read 7 h.memory (plus h.env layout.off_regs_15),
    read 7 h.memory (plus h.env layout.off_eip)]
private def direct (h : Host S) : SymbolicView S GuestDirect.Target := view![read 63 h.memory (plus h.env layout.off_xmm_regs_0),
    read 63 h.memory (plus h.env layout.off_xmm_regs_1),
    read 63 h.memory (plus h.env layout.off_xmm_regs_2),
    read 63 h.memory (plus h.env layout.off_xmm_regs_3),
    read 63 h.memory (plus h.env layout.off_xmm_regs_4),
    read 63 h.memory (plus h.env layout.off_xmm_regs_5),
    read 63 h.memory (plus h.env layout.off_xmm_regs_6),
    read 63 h.memory (plus h.env layout.off_xmm_regs_7),
    read 63 h.memory (plus h.env layout.off_xmm_regs_8),
    read 63 h.memory (plus h.env layout.off_xmm_regs_9),
    read 63 h.memory (plus h.env layout.off_xmm_regs_10),
    read 63 h.memory (plus h.env layout.off_xmm_regs_11),
    read 63 h.memory (plus h.env layout.off_xmm_regs_12),
    read 63 h.memory (plus h.env layout.off_xmm_regs_13),
    read 63 h.memory (plus h.env layout.off_xmm_regs_14),
    read 63 h.memory (plus h.env layout.off_xmm_regs_15),
    read 63 h.memory (plus h.env layout.off_xmm_regs_16),
    read 63 h.memory (plus h.env layout.off_xmm_regs_17),
    read 63 h.memory (plus h.env layout.off_xmm_regs_18),
    read 63 h.memory (plus h.env layout.off_xmm_regs_19),
    read 63 h.memory (plus h.env layout.off_xmm_regs_20),
    read 63 h.memory (plus h.env layout.off_xmm_regs_21),
    read 63 h.memory (plus h.env layout.off_xmm_regs_22),
    read 63 h.memory (plus h.env layout.off_xmm_regs_23),
    read 63 h.memory (plus h.env layout.off_xmm_regs_24),
    read 63 h.memory (plus h.env layout.off_xmm_regs_25),
    read 63 h.memory (plus h.env layout.off_xmm_regs_26),
    read 63 h.memory (plus h.env layout.off_xmm_regs_27),
    read 63 h.memory (plus h.env layout.off_xmm_regs_28),
    read 63 h.memory (plus h.env layout.off_xmm_regs_29),
    read 63 h.memory (plus h.env layout.off_xmm_regs_30),
    read 63 h.memory (plus h.env layout.off_xmm_regs_31),
    read 7 h.memory (plus h.env layout.off_opmask_regs_0),
    read 7 h.memory (plus h.env layout.off_opmask_regs_1),
    read 7 h.memory (plus h.env layout.off_opmask_regs_2),
    read 7 h.memory (plus h.env layout.off_opmask_regs_3),
    read 7 h.memory (plus h.env layout.off_opmask_regs_4),
    read 7 h.memory (plus h.env layout.off_opmask_regs_5),
    read 7 h.memory (plus h.env layout.off_opmask_regs_6),
    read 7 h.memory (plus h.env layout.off_opmask_regs_7),
    read 1 h.memory (plus h.env layout.off_segs_0_selector),
    read 1 h.memory (plus h.env layout.off_segs_1_selector),
    read 1 h.memory (plus h.env layout.off_segs_2_selector),
    read 1 h.memory (plus h.env layout.off_segs_3_selector),
    read 1 h.memory (plus h.env layout.off_segs_4_selector),
    read 1 h.memory (plus h.env layout.off_segs_5_selector),
    read 7 h.memory (plus h.env layout.off_segs_4_base),
    read 7 h.memory (plus h.env layout.off_segs_5_base),
    read 7 h.memory (plus h.env layout.off_cr_0),
    read 7 h.memory (plus h.env layout.off_cr_2),
    read 7 h.memory (plus h.env layout.off_cr_3),
    read 7 h.memory (plus h.env layout.off_cr_4)]

private def through (read : SymbolicView S A) (decode : SymbolicView A C) : SymbolicView S C :=
  fun v => (decode v).subst read

private def cpu (h : Host S) : SymbolicView S Cpu :=
  SymbolicView.append (gprs h) <|
    SymbolicView.append (direct h) <|
    SymbolicView.append (through (controlSource h) SymbolicProjection.control) <|
    SymbolicView.append (through (flagSource h) SymbolicProjection.flags) <|
    SymbolicView.append (through (apicSource h) SymbolicProjection.cr8) (x87 h)

private def equalExpr {s : TermSort} (a b : Expr S s) : Expr S .bool :=
  match s with
  | .bool => .eqBool a b
  | .bv w => .eqBv w a b
  | .array i w => .eqArray i w a b
  | .fp f => .eqFp f a b
  | .roundingMode => .eqRoundingMode a b

private def equalView : (C : Ctx) → SymbolicView S C → SymbolicView S C → Constraints S
  | [], _, _ => .atom (.boolLit true)
  | _ :: rest, a, b =>
    .cons (equalExpr (a .here) (b .here)) (equalView rest (fun v => a (.there v)) (fun v => b (.there v)))

private abbrev ByteAddr : Decl := ⟨"guest_address", .bv 64⟩
private def eachByte (f : B (ByteAddr :: S) → Expr (ByteAddr :: S) .bool) : Constraints S :=
  .forallBv "guest_address" 64 (.atom (f (.var .here)))

private def guestRam : M Guest :=
  (SymbolicView.drop Cpu (fun v => Expr.var v) : SymbolicView Guest [⟨"mem", .array 64 8⟩]) .here

private abbrev GuestRam : Ctx := [⟨"mem", .array 64 8⟩]
private abbrev FromX := X87 ++ GuestRam
private abbrev FromCr8 := GuestCr8.Target ++ FromX
private abbrev FromFlags := GuestFlags.Target ++ FromCr8
private abbrev FromControl := GuestControl.Target ++ FromFlags
private abbrev FromDirect := GuestDirect.Target ++ FromControl

private def fromControl : SymbolicView Guest FromControl :=
  SymbolicView.drop GuestDirect.Target
    (SymbolicView.drop GuestRegisters.Target (fun v => Expr.var v) : SymbolicView Guest FromDirect)

private def fromCr8 : SymbolicView Guest FromCr8 :=
  SymbolicView.drop GuestFlags.Target
    (SymbolicView.drop GuestControl.Target fromControl : SymbolicView Guest FromFlags)

private def targetControl : SymbolicView Guest GuestControl.Target := SymbolicView.take GuestControl.Target fromControl
private def targetCr8 : SymbolicView Guest GuestCr8.Target := SymbolicView.take GuestCr8.Target fromCr8
private def targetX87 : SymbolicView Guest X87 := SymbolicView.take X87
  (SymbolicView.drop GuestCr8.Target fromCr8 : SymbolicView Guest FromX)

private def targetValid : Constraints Guest :=
  .cons (GuestControl.targetValid.subst targetControl) <|
    .cons (GuestCr8.targetValid.subst targetCr8) <|
    .cons (Fsoa.Fild.targetValid.subst targetX87) <|
    eachByte fun a =>
      let canonical := canonicalAddressExpr a
      let ram := guestRam.weaken ByteAddr
      let byte := .select 64 8 ram a
      .boolAnd
        (.boolOr (covered ranges canonical) (.eqBv 8 byte (.bvLit 8 0)))
        (.eqBv 8 byte (.select 64 8 ram canonical))

def spaces (h : Host S) : StateSpaces :=
  let op := flagSource h (slot[4])
  { source := S, target := Guest, targetValid := targetValid
    sourceValid := .cons (every [nz h.env, ramLayoutValid h.memory,
      GuestControl.sourceValid.subst (controlSource h),
      -- QEMU 10.2.4 has POPCNT=55, and does not have the later APX flag family.
      .boolOr (.bvUlt 32 op (.bvLit 32 52)) (.eqBv 32 op (.bvLit 32 55)),
      Fsoa.Fild.targetValid.subst (x87 h)]) h.modelValid }

def mapping (h : Host S) : StateMapping (spaces h) where
  constraint := .and
    (equalView Cpu (fun v => (cpu h v).rename leftVar)
      (SymbolicView.take Cpu (fun v => Expr.var (rightVar S v))))
    (eachByte fun a => .eqBv 8
      (readGuest ((h.memory.rename leftVar).weaken ByteAddr) a)
      (.select 64 8 ((guestRam.rename (rightVar S)).weaken ByteAddr) a))

private def equivalent (h : Host S) : Constraints (S ++ S) := .and
    (equalView Cpu (fun v => (cpu h v).rename leftVar) (fun v => (cpu h v).rename (rightVar S)))
    (eachByte fun a => .eqBv 8
      (readGuest ((h.memory.rename leftVar).weaken ByteAddr) a)
      (readGuest ((h.memory.rename (rightVar S)).weaken ByteAddr) a))

section Proofs
variable [FPInterpretation]

private theorem equalExpr_iff (env : Env S) {s : TermSort} (a b : Expr S s) :
    Eval.evalBool env (equalExpr a b) = true ↔ Eval.eval env a = Eval.eval env b := by
  cases s with
  | bool | bv _ | fp _ | roundingMode => simp [equalExpr, Eval.evalBool, Eval.eval]
  | array iw vw =>
    change Eval.memEqual (Eval.eval env a) (Eval.eval env b) = true ↔ _
    rw [Eval.memEqual, List.all_eq_true]
    constructor
    · intro h
      apply Mem.ext
      intro i
      have claim := h i.toNat (List.mem_range.mpr i.isLt)
      simpa using claim
    · intro h i _
      simp [h]

private theorem equalView_iff (env : Env S) (C : Ctx) (a b : SymbolicView S C) :
    (equalView C a b).Holds env ↔ Subst.eval a env = Subst.eval b env := by
  induction C with
  | nil => simp [equalView, Constraints.Holds, Eval.evalBool, Eval.eval, Subst.eval]
  | cons d rest ih =>
    change (Eval.evalBool env (equalExpr (a .here) (b .here)) = true ∧
      (equalView rest (fun v => a (.there v)) (fun v => b (.there v))).Holds env) ↔
      Env.cons (d := d) (Eval.eval env (a .here)) (Subst.eval (fun v => a (.there v)) env) =
      Env.cons (d := d) (Eval.eval env (b .here)) (Subst.eval (fun v => b (.there v)) env)
    rw [Env.cons.injEq, equalExpr_iff, ih]

private theorem evalRight (e : Expr B' s) (a : Env A) (b : Env B') :
    Eval.eval (pairEnv a b) (e.rename (rightVar A)) = Eval.eval b e := by
  apply Expr.eval_rename
  intro sort v
  exact SymbolicView.lookup_right a b v

private theorem evalViewLeft (v : SymbolicView A C) (a : Env A) (b : Env B') :
    Subst.eval (fun x => (v x).rename leftVar) (pairEnv a b) = Subst.eval v a := by
  apply SymbolicView.env_ext
  intro sort x
  simp only [Subst.eval_lookup, eval_left]

private theorem evalViewRight (v : SymbolicView B' C) (a : Env A) (b : Env B') :
    Subst.eval (fun x => (v x).rename (rightVar A)) (pairEnv a b) = Subst.eval v b := by
  apply SymbolicView.env_ext
  intro sort x
  simp only [Subst.eval_lookup, evalRight]

private theorem evalGuestRam (cpuState : Env Cpu) (mem : Mem 64 8) :
    Eval.eval (pairEnv cpuState (.cons mem .nil : Env GuestRam)) guestRam = mem := by
  change Env.lookup (pairEnv cpuState (.cons mem .nil : Env GuestRam))
    (rightVar Cpu .here) = mem
  rw [SymbolicView.lookup_right]
  rfl

def observe (h : Host S) (s : Env S) : Env Guest :=
  pairEnv (A := Cpu) (B := GuestRam) (Subst.eval (cpu h) s)
    (.cons (ramValue (Eval.eval s h.memory)) .nil)

private theorem ramProjectionIff (m t : M S) (env : Env S) :
    (eachByte fun a => .eqBv 8 (readGuest (m.weaken ByteAddr) a)
      (.select 64 8 (t.weaken ByteAddr) a)).Holds env ↔
      ramValue (Eval.eval env m) = Eval.eval env t := by
  rw [Mem.ext_iff]
  change (∀ a : BitVec 64, Eval.evalBool (.cons (d := ByteAddr) a env)
    (.eqBv 8 (readGuest (m.weaken ByteAddr) (.var .here))
      (.select 64 8 (t.weaken ByteAddr) (.var .here))) = true) ↔ _
  simp only [Eval.evalBool, Eval.eval, beq_iff_eq,
    eval_readGuest, Expr.eval_weaken, Eval.memLoad]
  rfl

private theorem ramEquivalentIff (m n : M S) (env : Env S) :
    (eachByte fun a => .eqBv 8 (readGuest (m.weaken ByteAddr) a)
      (readGuest (n.weaken ByteAddr) a)).Holds env ↔
      ramValue (Eval.eval env m) = ramValue (Eval.eval env n) := by
  rw [Mem.ext_iff]
  change (∀ a : BitVec 64, Eval.evalBool (.cons (d := ByteAddr) a env)
    (.eqBv 8 (readGuest (m.weaken ByteAddr) (.var .here))
      (readGuest (n.weaken ByteAddr) (.var .here))) = true) ↔ _
  simp only [Eval.evalBool, Eval.eval, beq_iff_eq, eval_readGuest, Expr.eval_weaken]
  rfl

theorem mapping_iff (h : Host S) (s : Env S) (t : Env Guest) :
    (mapping h).Relates s t ↔ observe h s = t := by
  change (mapping h).constraint.Holds (pairEnv s t) ↔ _
  obtain ⟨tc, tm, ht⟩ := exists_pair (A := Cpu) (B := GuestRam) t
  cases tm with
  | cons mem tail =>
    cases tail
    rw [ht]
    unfold mapping observe
    simp only [pair_eq_iff, Constraints.Holds, Env.cons.injEq, and_true]
    let tm : Env GuestRam := .cons mem .nil
    let target : Env Guest := pairEnv (A := Cpu) (B := GuestRam) tc tm
    let right : SymbolicView (S ++ Guest) Guest := fun v => .var (rightVar S v)
    have hc := equalView_iff (pairEnv s target) Cpu
      (fun v => (cpu h v).rename leftVar) (SymbolicView.take Cpu right)
    have evalRightView : Subst.eval right (pairEnv s target) = target :=
      SymbolicView.eval_right s target
    rw [evalViewLeft, SymbolicView.eval_take, evalRightView, show splitEnv Cpu target = (tc,tm) from split_pair tc tm] at hc
    have hr := ramProjectionIff (h.memory.rename (leftVar (B := Guest)))
      (guestRam.rename (rightVar S)) (pairEnv s target)
    rw [eval_left, evalRight, show Eval.eval target guestRam = mem from evalGuestRam tc mem] at hr
    exact and_congr hc hr

theorem equivalent_iff (h : Host S) (s t : Env S) :
    (equivalent h).Holds (pairEnv s t) ↔ observe h s = observe h t := by
  unfold equivalent observe
  simp only [pair_eq_iff, Constraints.Holds, equalView_iff, evalViewLeft, evalViewRight,
    Env.cons.injEq, and_true]
  have heq := ramEquivalentIff (h.memory.rename (leftVar (B := S)))
    (h.memory.rename (rightVar S)) (pairEnv s t)
  rw [eval_left, evalRight] at heq
  exact and_congr Iff.rfl heq

def quotient (h : Host S) : SourceQuotient (spaces h) where
  equivalent := equivalent h
  equivalence := {
    refl := fun s => (equivalent_iff h s.val s.val).mpr rfl
    symm := fun e => (equivalent_iff h _ _).mpr ((equivalent_iff h _ _).mp e).symm
    trans := fun e f => (equivalent_iff h _ _).mpr
      (((equivalent_iff h _ _).mp e).trans ((equivalent_iff h _ _).mp f)) }

theorem respectsQuotient (h : Host S) : (mapping h).RespectsQuotient (quotient h) := by
  intro a b t _ _ _ heq
  have same := (equivalent_iff h a b).mp heq
  exact (mapping_iff h a t).trans ((Iff.of_eq (congrArg (fun o => o = t) same)).trans
    (mapping_iff h b t).symm)


private theorem evalThrough (read : SymbolicView S A) (decode : SymbolicView A C) (env : Env S) :
    Subst.eval (through read decode) env = Subst.eval decode (Subst.eval read env) := by
  apply SymbolicView.env_ext
  intro sort v
  simp only [Subst.eval_lookup, through, Expr.eval_subst]

private def containsValue (a : BitVec 64) (r : Range) : Bool :=
  BitVec.ule (BitVec.ofNat 64 r.2.1) a &&
    BitVec.ule a (BitVec.ofNat 64 (r.2.1 + r.2.2.1 - 1))

private def coveredValue (rs : List Range) (a : BitVec 64) : Bool :=
  rs.foldr (fun r rest => containsValue a r || rest) false

private theorem evalCovered (rs : List Range) (a : B S) (env : Env S) :
    Eval.eval env (covered rs a) = coveredValue rs (Eval.eval env a) := by
  induction rs with
  | nil => rfl
  | cons r rs ih =>
    simp only [covered, coveredValue, containsValue, List.foldr_cons, inRange, Eval.eval]
    change (_ || Eval.eval env (covered rs a)) = (_ || coveredValue rs (Eval.eval env a))
    rw [ih]

private theorem readGuestFrom_zero (rs : List Range) (a : B S) (m : M S) (env : Env S)
    (outside : Eval.eval env (covered rs a) = false) :
    Eval.eval env (readGuestFrom rs m a) = 0 := by
  induction rs with
  | nil => rfl
  | cons r rs ih =>
    have noHit : (Eval.eval env (inRange a r) || Eval.eval env (covered rs a)) = false := outside
    rw [Bool.or_eq_false_iff] at noHit
    unfold readGuestFrom
    rw [List.foldr_cons]
    simp only [Eval.eval, noHit.1, Bool.false_eq_true, ite_false]
    exact ih noHit.2

private theorem ramValue_zero (m : Mem 64 8) (a : BitVec 64) (outside : coveredValue ranges (canonicalGuestAddress a) = false) :
    ramValue m a = 0 := by
  let env : Env RamArgs := .cons (canonicalGuestAddress a) (.cons m .nil)
  apply readGuestFrom_zero ranges (.var .here) (.var (.there .here)) env
  rw [evalCovered]
  exact outside

private theorem boolAnd_iff (env : Env S) (x y : Expr S .bool) :
    Eval.evalBool env (.boolAnd x y) = true ↔ Eval.evalBool env x = true ∧ Eval.evalBool env y = true := by
  simp [Eval.evalBool, Eval.eval]

private theorem cpuEval (h : Host S) (s : Env S) :
    Subst.eval (cpu h) s =
      pairEnv (Subst.eval (gprs h) s)
        (pairEnv (Subst.eval (direct h) s)
          (pairEnv (GuestControl.project (Subst.eval (controlSource h) s))
            (pairEnv (Subst.eval SymbolicProjection.flags (Subst.eval (flagSource h) s))
              (pairEnv (GuestCr8.project (Subst.eval (apicSource h) s)) (Subst.eval (x87 h) s))))) := by
  simp only [cpu, SymbolicView.eval_append, evalThrough, SymbolicProjection.control_eval,
    SymbolicProjection.cr8_eval]


omit [FPInterpretation] in
private theorem castCons {A B : Ctx} (e : A = B) (d : Decl) (v : Denote d.sort) (a : Env A) :
    cast (congrArg Env (congrArg (List.cons d) e)) (Env.cons (d := d) v a) =
      Env.cons (d := d) v (cast (congrArg Env e) a) := by
  cases e
  rfl

omit [FPInterpretation] in
private theorem pairAssoc {A B C : Ctx} (a : Env A) (b : Env B) (c : Env C) :
    cast (congrArg Env (List.append_assoc A B C)) (pairEnv (pairEnv a b) c) =
      pairEnv a (pairEnv b c) := by
  induction a with
  | nil => rfl
  | @cons d rest v a ih =>
    change cast (congrArg Env (congrArg (List.cons d) (List.append_assoc rest B C)))
      (Env.cons (d := d) v (pairEnv (pairEnv a b) c)) = _
    rw [castCons (List.append_assoc rest B C), ih]
    rfl

private theorem observeParts (h : Host S) (s : Env S) :
    observe h s =
      pairEnv (A := GuestRegisters.Target) (B := FromDirect) (Subst.eval (gprs h) s)
        (pairEnv (A := GuestDirect.Target) (B := FromControl) (Subst.eval (direct h) s)
          (pairEnv (A := GuestControl.Target) (B := FromFlags)
            (GuestControl.project (Subst.eval (controlSource h) s))
            (pairEnv (A := GuestFlags.Target) (B := FromCr8)
              (Subst.eval SymbolicProjection.flags (Subst.eval (flagSource h) s))
              (pairEnv (A := GuestCr8.Target) (B := FromX)
                (GuestCr8.project (Subst.eval (apicSource h) s))
                (pairEnv (A := X87) (B := GuestRam) (Subst.eval (x87 h) s)
                  (.cons (ramValue (Eval.eval s h.memory)) .nil)))))) := by
  unfold observe
  rw [cpuEval]
  simp only [← pairAssoc, cast_eq]
private theorem controlOfObservation (h : Host S) (s : Env S) :
    Subst.eval targetControl (observe h s) = GuestControl.project (Subst.eval (controlSource h) s) := by
  unfold targetControl fromControl
  simp only [SymbolicView.eval_take, SymbolicView.eval_drop, SymbolicView.eval_vars,
    observeParts, split_pair]

private theorem cr8OfObservation (h : Host S) (s : Env S) :
    Subst.eval targetCr8 (observe h s) = GuestCr8.project (Subst.eval (apicSource h) s) := by
  unfold targetCr8 fromCr8 fromControl
  simp only [SymbolicView.eval_take, SymbolicView.eval_drop, SymbolicView.eval_vars,
    observeParts, split_pair]

private theorem x87OfObservation (h : Host S) (s : Env S) :
    Subst.eval targetX87 (observe h s) = Subst.eval (x87 h) s := by
  unfold targetX87 fromCr8 fromControl
  simp only [SymbolicView.eval_take, SymbolicView.eval_drop, SymbolicView.eval_vars,
    observeParts, split_pair]

private theorem memoryOfObservation (h : Host S) (s : Env S) :
    Eval.eval (observe h s) guestRam = ramValue (Eval.eval s h.memory) :=
  evalGuestRam _ _

private theorem targetValidFromObs (h : Host S) (s : Env S)
    (valid : (spaces h).sourceValid.Holds s) : (spaces h).targetValid.Holds (observe h s) := by
  have constraints := valid
  change (Eval.evalBool s (every _) = true ∧ h.modelValid.Holds s) at constraints
  have hparts := constraints.1
  simp only [every, List.foldr_cons, List.foldr_nil, boolAnd_iff] at hparts
  have controlValid : Eval.evalBool (Subst.eval (controlSource h) s)
      GuestControl.sourceValid = true := by
    have hc := hparts.2.2.1
    simpa only [Eval.evalBool, Expr.eval_subst] using hc
  have x87Valid : Eval.evalBool (Subst.eval (x87 h) s) Fsoa.Fild.targetValid = true := by
    have hx := hparts.2.2.2.2.1
    simpa only [Eval.evalBool, Expr.eval_subst] using hx
  have controlOk := (GuestControl.targetValid_iff _).2 (GuestControl.project_valid _ controlValid)
  have cr8Ok := GuestCr8.project_valid (Subst.eval (apicSource h) s)
  change targetValid.Holds (observe h s)
  unfold targetValid
  simp only [Constraints.cons, Constraints.Holds, Eval.evalBool, Expr.eval_subst, controlOfObservation,
    cr8OfObservation, x87OfObservation]
  refine ⟨controlOk, cr8Ok, x87Valid, ?_⟩
  intro a
  let t := observe h s
  let env : Env (ByteAddr :: Guest) := .cons a t
  let g := guestRam.weaken ByteAddr
  let i : B (ByteAddr :: Guest) := .var .here
  let j := canonicalAddressExpr i
  change Eval.evalBool env (.boolAnd
    (.boolOr (covered ranges j) (.eqBv 8 (.select 64 8 g i) (.bvLit 8 0)))
    (.eqBv 8 (.select 64 8 g i) (.select 64 8 g j))) = true
  rw [boolAnd_iff]
  have index : Eval.eval env i = a := rfl
  have canonical : Eval.eval env j = canonicalGuestAddress a := evalCanonicalAddress i env
  have memory : Eval.eval env g = ramValue (Eval.eval s h.memory) :=
    (Expr.eval_weaken ByteAddr guestRam a t).trans (memoryOfObservation h s)
  constructor
  · simp only [Eval.evalBool, Eval.eval, evalCovered, index, canonical, memory, Eval.memLoad]
    change (coveredValue ranges (canonicalGuestAddress a) ||
      (ramValue (Eval.eval s h.memory) a == 0)) = true
    by_cases mapped : coveredValue ranges (canonicalGuestAddress a) = true
    · simp [mapped]
    · have absent := Bool.eq_false_of_not_eq_true mapped
      simp [absent, ramValue_zero (Eval.eval s h.memory) a absent]
  · simp only [Eval.evalBool, Eval.eval, index, canonical, memory, Eval.memLoad, beq_iff_eq]
    unfold ramValue
    simp only [Mem.read_ofFn]
    rw [canonicalGuestAddress_idem]

theorem mappingForward (h : Host S) (s : Env S) (valid : (spaces h).sourceValid.Holds s) :
    ∃ t, (spaces h).targetValid.Holds t ∧ (mapping h).Relates s t ∧
      ∀ t', (spaces h).targetValid.Holds t' → (mapping h).Relates s t' → t' = t := by
  refine ⟨observe h s, targetValidFromObs h s valid, (mapping_iff h s _).mpr rfl, ?_⟩
  intro t' _ rel
  exact ((mapping_iff h s t').mp rel).symm


section RamInverse
set_option maxHeartbeats 60000
private theorem readGuestFrom_backing (rs : List Range) (m : M S) (a : B S) (s : Env S) :
    Eval.eval s (readGuestFrom rs m a) =
      ((rs.find? (containsValue (Eval.eval s a))).map
        (fun r => Eval.eval s (hostAddress m a r))).elim 0 (Eval.eval s m) := by
  induction rs with
  | nil => rfl
  | cons r rs ih =>
    change Eval.eval s (.ite (inRange a r) (.select 64 8 m (hostAddress m a r))
      (readGuestFrom rs m a)) = _
    have guard : Eval.eval s (inRange a r) = containsValue (Eval.eval s a) r := rfl
    simp only [Eval.eval, guard, Eval.memLoad, List.find?_cons]
    cases q : containsValue (Eval.eval s a) r <;> simp [ih]

/-- Resolve a guest byte all the way to its address in the host AYXG memory.
This is the same FlatRange, RAMBlock.host, and displacement used by readGuest. -/
def backingAddress (host : Mem 64 8) (guest : BitVec 64) : Option (BitVec 64) :=
  let address := canonicalGuestAddress guest
  let env : Env RamArgs := .cons address (.cons host .nil)
  (ranges.find? (containsValue address)).map
    (fun r => Eval.eval env (hostAddress (.var (.there .here)) (.var .here) r))

theorem ramValue_backing (host : Mem 64 8) (a : BitVec 64) :
    ramValue host a = (backingAddress host a).elim 0 host := by
  let ca := canonicalGuestAddress a
  let env : Env RamArgs := .cons (d := ⟨"address", .bv 64⟩) ca
    (.cons (d := ⟨"host_mem", .array 64 8⟩) host .nil)
  let mem : M RamArgs := .var (.there .here)
  let addr : B RamArgs := .var .here
  have em : Eval.eval env mem = host := rfl
  have ea : Eval.eval env addr = ca := rfl
  have h := readGuestFrom_backing ranges mem addr env
  rw [em, ea] at h
  exact h

omit [FPInterpretation] in
private theorem covered_isSome (rs : List Range) (a : BitVec 64) :
    coveredValue rs a = (rs.find? (containsValue a)).isSome := by
  induction rs with
  | nil => rfl
  | cons r rs ih =>
    change (containsValue a r || coveredValue rs a) = _
    cases q : containsValue a r <;> simp [q, ih]

private theorem targetRamFacts (guest : Env Guest) (valid : targetValid.Holds guest)
    (address : BitVec 64) :
    (coveredValue ranges (canonicalGuestAddress address) = true ∨ Eval.eval guest guestRam address = BitVec.ofNat 8 0) ∧
      Eval.eval guest guestRam address = Eval.eval guest guestRam (canonicalGuestAddress address) := by
  have h := valid.2.2.2 address
  let env : Env (ByteAddr :: Guest) := .cons address guest
  let m := guestRam.weaken ByteAddr
  let a : B (ByteAddr :: Guest) := .var .here
  let ca := canonicalAddressExpr a
  change Eval.evalBool env (.boolAnd
    (.boolOr (covered ranges ca) (.eqBv 8 (.select 64 8 m a) (.bvLit 8 0)))
    (.eqBv 8 (.select 64 8 m a) (.select 64 8 m ca))) = true at h
  rw [boolAnd_iff] at h
  have ha : Eval.eval env a = address := rfl
  have hca : Eval.eval env ca = canonicalGuestAddress address := evalCanonicalAddress a env
  have hm : Eval.eval env m = Eval.eval guest guestRam := Expr.eval_weaken ByteAddr guestRam address guest
  simpa only [Eval.evalBool, Eval.eval, evalCovered, ha, hca, hm, Eval.memLoad,
    Bool.or_eq_true, beq_iff_eq] using h

private noncomputable def writeBacking (locate : BitVec 64 → Option (BitVec 64))
    (host guest : Mem 64 8) : Mem 64 8 := by
  classical
  exact Mem.ofFn fun p => if h : ∃ a, locate a = some p then guest (Classical.choose h) else host p

omit [FPInterpretation] in
private theorem writeBacking_read (locate : BitVec 64 → Option (BitVec 64)) (host guest : Mem 64 8)
    (unmapped : ∀ a, locate a = none → guest a = 0)
    (shared : ∀ a b p, locate a = some p → locate b = some p → guest a = guest b) (a : BitVec 64) :
    (locate a).elim 0 (writeBacking locate host guest) = guest a := by
  classical
  cases ha : locate a with
  | none => exact (unmapped a ha).symm
  | some p =>
    have h : ∃ b, locate b = some p := ⟨a, ha⟩
    change writeBacking locate host guest p = guest a
    unfold writeBacking
    rw [Mem.read_ofFn, dite_eq_left h]
    exact shared (Classical.choose h) a p (Classical.choose_spec h) ha

/-- Write the guest byte once at each physical backing address; leave all
other host bytes untouched. The alias law makes the representative choice
irrelevant whenever the backing does not identify unrelated guest bytes. -/
noncomputable def installGuestRam (host guest : Mem 64 8) : Mem 64 8 :=
  writeBacking (backingAddress host) host guest

theorem installGuestRam_frame (host guest : Mem 64 8) (p : BitVec 64)
    (outside : ∀ a, backingAddress host a ≠ some p) :
    installGuestRam host guest p = host p := by
  classical
  have h : ¬ ∃ a, backingAddress host a = some p := fun ⟨a, ha⟩ => outside a ha
  simp [installGuestRam, writeBacking, h]

/-- Constructive backward RAM leg, using the actual backing-pointer reads.
The two layout facts are about the prepared host representative: physical
blocks may not identify different canonical bytes, and writing the RAM
payload may not rewrite the model's own FlatView and RAMBlock pointers. -/
theorem installGuestRam_readback (seed : Mem 64 8) (guest : Env Guest) (valid : targetValid.Holds guest)
    (separated : ∀ a b p, backingAddress seed a = some p → backingAddress seed b = some p →
      canonicalGuestAddress a = canonicalGuestAddress b)
    (stable : ∀ a, backingAddress (installGuestRam seed (Eval.eval guest guestRam)) a =
      backingAddress seed a) :
    ramValue (installGuestRam seed (Eval.eval guest guestRam)) = Eval.eval guest guestRam := by
  let g : Mem 64 8 := Eval.eval guest guestRam
  have unmapped (a : BitVec 64) (hit : backingAddress seed a = none) : g a = 0 := by
    have absent : (ranges.find? (containsValue (canonicalGuestAddress a))) = none := by
      simpa only [backingAddress, Option.map_eq_none_iff] using hit
    have notCovered : coveredValue ranges (canonicalGuestAddress a) ≠ true := by
      rw [covered_isSome, absent]
      decide
    exact (targetRamFacts guest valid a).1.resolve_left notCovered
  have shared (a b p : BitVec 64) (aa : backingAddress seed a = some p) (bb : backingAddress seed b = some p) :
      g a = g b := by
    have same := congrArg g (separated a b p aa bb)
    exact (targetRamFacts guest valid a).2.trans
      (same.trans (targetRamFacts guest valid b).2.symm)
  apply Mem.ext
  intro a
  calc
    ramValue (installGuestRam seed g) a =
        (backingAddress (installGuestRam seed g) a).elim 0 (installGuestRam seed g) :=
      ramValue_backing _ _
    _ = (backingAddress seed a).elim 0 (installGuestRam seed g) := by rw [stable a]
    _ = g a := writeBacking_read (backingAddress seed) seed g unmapped shared a

end RamInverse

/-- The source contract must supply a valid representative for each valid
guest state. The native breakpoints only witness particular representatives. -/
def GuestRepresentable (h : Host S) : Prop :=
  ∀ t : Env Guest, (spaces h).targetValid.Holds t →
    ∃ s : Env S, (spaces h).sourceValid.Holds s ∧ observe h s = t

def lossless (h : Host S) (coverage : GuestRepresentable h) :
    LosslessStateMapping (spaces h) (quotient h) := by
  refine ⟨mapping h, respectsQuotient h, ⟨mappingForward h, ?_⟩⟩
  intro t ht
  obtain ⟨s, hs, represents⟩ := coverage t ht
  refine ⟨s, hs, (mapping_iff h s t).mpr represents, ?_⟩
  intro other _ relates
  exact (equivalent_iff h other s).mpr (((mapping_iff h other t).mp relates).trans represents.symm)
end Proofs
end QemuStepFsoa

namespace QemuCombined
open Ayxg.QfAbv Ayxg.LTS.QfAbv Fsoa
open Ayxg.QfAbv.JsonCodec (asSort field)
open Futamura.Reference
open Futamura.Sketch (Observations ProjectionSpec System)

abbrev Native := QemuStepFsoa.Native
abbrev Transition := SymbolicTransition Unit Native
abbrev Seed := StateUpdate Native Native

/-- Unchanged sparse assignments share the corresponding identity-update tail. -/
private def patch (changes : List (String × TypedExpr Native)) :
    {D : Ctx} → StateUpdate Native D → Except String (StateUpdate Native D)
  | [], .nil => if changes.isEmpty then pure .nil else throw "undeclared QEMU slot"
  | d :: _, .cons old rest => do
    if changes.isEmpty then return .cons old rest
    match changes.lookup d.name with
    | none => return .cons old (← patch changes rest)
    | some value =>
      return .cons (← asSort d.sort value) (← patch (changes.filter (·.1 != d.name)) rest)

/-- The FSOA relation takes continuing transitions; retain terminal and
unmodeled counts alongside it so this input cannot certify their coverage. -/
structure NativeEdges where
  edges : List Transition := []
  terminal : Nat := 0
  unmodeled : Nat := 0
  shards : Nat := 0

private def addShard (image : String) (acc : NativeEdges) (ref : NativeCar.ShardRef) (s : NativeShard.Shard) :
    IO NativeEdges := do
  unless ref.image == image do throw (IO.userError "QEMU ELF digest differs from the monitored image")
  if h : s.context = Native then
    let edges : Array (NativeShard.Edge Native) := h ▸ s.edges
    let identity := StateUpdate.identity Native
    let pc : Expr Native (.bv 64) := .var (slot[17])
    let (out, terminal) ← edges.foldlM (fun (out, terminal) e => do
      let summary ← IO.ofExcept (field e.original "summary")
      if (field summary "external_effect").isOk then
        throw (IO.userError s!"QEMU external effect at {e.source} needs its boundary semantics")
      let kind ← IO.ofExcept ((field e.target "kind").bind Lean.Json.getStr?)
      if kind == "address" || kind == "symbolic" then
        let next ← IO.ofExcept (patch e.update identity)
        let guard := Expr.boolAnd (.eqBv 64 pc (.bvLit 64 e.source)) e.nativeGuard
        return (⟨(), some (), ⟨guard, next⟩⟩ :: out, terminal)
      else
        return (out, terminal + 1)) ([], acc.terminal)
    return ⟨out ++ acc.edges, terminal, acc.unmodeled + s.unmodeled.size, acc.shards + 1⟩
  else throw (IO.userError "unexpected QEMU register context")


def loadEdges (image : String) (modelPath : System.FilePath) : IO NativeEdges :=
  NativeCar.foldSelected modelPath (fun _ => true) {} (addShard image)

def NativeEdges.system (a : NativeEdges) : System Native Transition where
  transAt := fun _ => Ayxg.Enumeration.ofList a.edges
  edgeSemantics := SymbolicTransition.edgeSemantics


end QemuCombined

namespace QemuCombined.Captured
open Ayxg.QfAbv Ayxg.LTS.QfAbv Fsoa

private structure LoadRange where
  va : Nat
  offset : Nat
  fileSize : Nat
  memorySize : Nat

private def wordLE (bytes : ByteArray) (offset width : Nat) : Nat :=
  (List.range width).foldl (fun n i => n + bytes[offset + i]!.toNat * 256^i) 0

private def segments (bytes : ByteArray) (kind : Nat) : Except String (List LoadRange) := do
  unless bytes.size ≥ 64 && wordLE bytes 0 4 == 0x464c457f &&
      bytes[4]! == 2 && bytes[5]! == 1 && wordLE bytes 16 2 == kind &&
      wordLE bytes 18 2 == 62 do
    throw "expected a little-endian x86-64 ELF image"
  let offset := wordLE bytes 32 8
  let width := wordLE bytes 54 2
  let count := wordLE bytes 56 2
  unless width == 56 && count > 0 && offset + width * count ≤ bytes.size do
    throw "invalid ELF program header table"
  (List.range count).foldlM (fun rows i => do
    let p := offset + i * width
    if wordLE bytes p 4 != 1 then return rows
    let fileOffset := wordLE bytes (p + 8) 8
    let address := wordLE bytes (p + 16) 8
    let fileSize := wordLE bytes (p + 32) 8
    let memorySize := wordLE bytes (p + 40) 8
    unless fileSize ≤ memorySize && (fileSize == 0 || fileOffset + fileSize ≤ bytes.size) do
      throw "truncated ELF load segment"
    return ⟨address, fileOffset, fileSize, memorySize⟩ :: rows) []

/-- Load captured bytes at their original addresses and at the model aliases
of the main executable. Bytes absent from a core are left to the input. -/
private def snapshotMemory (qemuElf path stackPath : System.FilePath) (stackBase slide : Nat)
    (failed : List Nat) :
    IO (Mem 64 8 → Mem 64 8) := do
  let image ← IO.FS.readBinFile qemuElf
  let core ← IO.FS.readBinFile path
  let stack ← IO.FS.readBinFile stackPath
  unless stack.size == 4096 do throw (IO.userError "truncated stopped stack page")
  let program ← IO.ofExcept (segments image 3)
  let captured := (← IO.ofExcept (segments core 4)).filter fun r =>
    !failed.any (fun n => r.va ≤ n && n < r.va + r.memorySize)
  let read (addr : Nat) := (captured.find? (fun r => r.va ≤ addr && addr < r.va + r.fileSize)).map
    (fun r => BitVec.ofNat 8 core[r.offset + (addr - r.va)]!.toNat)
  return fun base => Mem.ofFn fun address =>
    let n := address.toNat
    let modelAddress := program.any (fun r =>
      0x400000 + r.va ≤ n && n < 0x400000 + r.va + r.memorySize)
    let native := if modelAddress then n + slide else n
    if stackBase ≤ native && native < stackBase + stack.size then
      BitVec.ofNat 8 stack[native - stackBase]!.toNat
    else (read native).getD (base address)

private def writeSlot {s : TermSort} (value : Denote s) :
    {D : Ctx} → Var D s → Env D → Env D
  | _ :: _, .here, .cons _ tail => .cons value tail
  | _ :: _, .there v, .cons head tail => .cons head (writeSlot value v tail)

private theorem lookup_writeSlot {s : TermSort} (value : Denote s) {D : Ctx}
    (v : Var D s) (env : Env D) : Env.lookup (writeSlot value v env) v = value := by
  induction v with
  | here => cases env; rfl
  | there v ih =>
    cases env with | cons head tail => exact ih value tail

private def captureMemory (snapshot : Mem 64 8 → Mem 64 8)
    (guestOverlay : Mem 64 8 → Mem 64 8) (env : Env Native) : Env Native :=
  let memory : Var Native (.array 64 8) := slot[90]
  writeSlot (guestOverlay (snapshot (Env.lookup env memory))) memory env



end QemuCombined.Captured

namespace QemuStepFsoa
open Ayxg.QfAbv Fsoa
variable [FPInterpretation] [QemuMupuReceipt.CaptureLayout]

/-- Load exposes the backing memory, not an already-running guest CPU. -/
abbrev LoadedMemory : Ctx := [⟨"mem", .array 64 8⟩]

def loadedMemory (memory : M S) (state : Env S) : Env LoadedMemory :=
  .cons (ramValue (Eval.eval state memory)) .nil

private def onlyRAM : M LoadedMemory := .var .here

def loadedMemorySpaces (memory : M S) : StateSpaces where
  source := S
  target := LoadedMemory
  sourceValid := .atom (ramLayoutValid memory)
  targetValid := eachByte fun a =>
    let canonical := canonicalAddressExpr a
    let ram := onlyRAM.weaken ByteAddr
    let byte := .select 64 8 ram a
    .boolAnd
      (.boolOr (covered ranges canonical) (.eqBv 8 byte (.bvLit 8 0)))
      (.eqBv 8 byte (.select 64 8 ram canonical))

def loadedMemoryMapping (memory : M S) : StateMapping (loadedMemorySpaces memory) where
  constraint := eachByte fun a => .eqBv 8 (readGuest (memory.rename leftVar |>.weaken ByteAddr) a)
    (.select 64 8 ((onlyRAM.rename (rightVar S)).weaken ByteAddr) a)

def loadedMemoryEquivalent (memory : M S) : Constraints (S ++ S) :=
  eachByte fun a => .eqBv 8
    (readGuest ((memory.rename leftVar).weaken ByteAddr) a)
    (readGuest ((memory.rename (rightVar S)).weaken ByteAddr) a)

end QemuStepFsoa

namespace QemuCombined.Captured
open Ayxg.QfAbv Ayxg.LTS.QfAbv Fsoa
open Futamura Futamura.Sketch
open QemuMupuReceipt
variable [FPInterpretation]

private abbrev Edge := SymbolicTransition Unit Native
private abbrev Seed := List (String × Nat × Nat)
private abbrev Snapshot := Mem 64 8 → Mem 64 8

variable [d : CaptureData] [layout : CaptureLayout]

def libraryModels : List LibraryModel := d.libraries

def libraryAt (runtimePC : Nat) : Option LibraryModel :=
  libraryModels.find? fun lib => lib.mappings.any fun (start, stop, _) =>
    start ≤ runtimePC && runtimePC < stop

/-- Look up the native shard for a captured address. The callback receives
    object-relative model data, not rebased executable transitions. -/
def foldLibraryAt (runtimePC : Nat) (initial : α)
    (visit : α → LibraryModel → Futamura.Reference.NativeCar.ShardRef →
      Futamura.Reference.NativeShard.Shard → IO α) : IO α := do
  let some lib := libraryAt runtimePC
    | throw (IO.userError s!"no captured linked library at {runtimePC}")
  let site := runtimePC - lib.runtimeBase
  Futamura.Reference.NativeCar.foldSelected ⟨lib.archive⟩
    (fun ref => ref.start ≤ site && site < ref.stop) initial (fun acc ref shard => do
      unless ref.image == lib.image do
        throw (IO.userError s!"{lib.objectName}: CAR digest differs from the captured ELF")
      visit acc lib ref shard)

/-- Bind exactly the measured coordinates. Unobserved extensions are
    quantified inside the challenge, never supplied by its caller. -/
private def observedWord : (s : TermSort) → Nat → Nat → Denote s → Denote s
  | .bv w, width, value, old => BitVec.ofNat w (old.toNat / 2^width * 2^width + value)
  | _, _, _, old => old

private def applyObserved (words : Seed) : {D : Ctx} → Env D → Env D
  | [], .nil => .nil
  | d :: _, .cons value tail =>
    let next := match words.lookup d.name with
      | none => value
      | some (width, val) => observedWord d.sort width val value
    .cons next (applyObserved words tail)

private def stackReturns (slots : List (Nat × Nat)) (m : Mem 64 8) : Mem 64 8 :=
  Mem.ofFn fun a => match slots.find? (fun p => p.1 ≤ a.toNat && a.toNat < p.1 + 8) with
  | none => m a
  | some (base, pc) => BitVec.ofNat 8 (pc / 256^(a.toNat - base))

private def loadEntry (snap : Snapshot) (base : Env Native) : Env Native :=
  captureMemory snap (stackReturns [(d.loadExit.rsp - 8, d.loadExit.pc),
    (d.loadEntry.rsp, d.loadReturn)]) (applyObserved d.loadEntry.registers base)

private def stepEntry (snap : Snapshot) (base : Env Native) : Env Native :=
  captureMemory snap (stackReturns [(d.stepEntry.rsp, d.stepExit.pc)])
    (applyObserved d.stepEntry.registers base)

private def modelPC : Expr Native (.bv 64) := .var (slot[17])
private def stackPtr : Expr Native (.bv 64) := .var (slot[4])
private def firstArg : Expr Native (.bv 64) := .var (slot[7])
private def memory : Expr Native (.array 64 8) := .var (slot[90])
-- ===== WIP review: consumer-side relocation and rewriting are unverified.
-- Whole-model accumulation also prevents bounded-memory lookup.
-- The stored CAR is the source model. The captured address map is only
-- used here, while translating the source and successor coordinates of an
-- invocation. No saved state or archived expression is rewritten on disk.
private def pcSlot : Var Native (.bv 64) := slot[17]
private def spSlot : Var Native (.bv 64) := slot[4]
private def ramSlot : Var Native (.array 64 8) := slot[90]

private def canonicalMainPC (pc : Expr Native (.bv 64)) : Expr Native (.bv 64) :=
  let ranges : List (Nat × Nat) := d.mainExecRanges
  ranges.foldr (fun (lo, hi) otherwise =>
    .ite
      (.boolAnd (.bvUle 64 (.bvLit 64 lo) pc) (.bvUlt 64 pc (.bvLit 64 hi)))
      (.bvBin .sub 64 pc (.bvLit 64 d.loadExit.slide)) otherwise) pc

private def replaceUpdate {ty : TermSort} (value : Expr Native ty) :
    {D : Ctx} → Var D ty → StateUpdate Native D → StateUpdate Native D
  | _ :: _, .here, .cons _ tail => .cons value tail
  | _ :: _, .there v, .cons head tail => .cons head (replaceUpdate value v tail)

private def inputView (σ : Subst Native Native) :
    {D : Ctx} → StateUpdate Native D → StateUpdate Native D
  | [], .nil => .nil
  | _ :: _, .cons head tail => .cons (head.subst σ) (inputView σ tail)

private def ipv (pc : Nat) : Expr Native (.bv 64) := .bvLit 64 pc

private def literalNat (word : String) : Option Nat :=
  if word.startsWith "0x" then
    ((word.drop 2).toString.toList.foldlM (fun n c =>
      if '0' ≤ c && c ≤ '9' then some (16*n + c.toNat - '0'.toNat)
      else if 'a' ≤ c && c ≤ 'f' then some (16*n + c.toNat - 'a'.toNat + 10)
      else none) 0)
  else word.toNat?

private def ripDisplacement (operand : String) : Option Int :=
  match operand.splitOn " " with
  | ["rip"] => some 0
  | ["rip", "+", n] => Int.ofNat <$> literalNat n
  | ["rip", "-", n] => (fun d => -(Int.ofNat d)) <$> literalNat n
  | _ => none

private def leaOperand (disassembly : String) : Option (String × Int) := do
  let [beforeBracket, operand] := disassembly.splitOn "[" | none
  let [where_, ""] := operand.splitOn "]" | none
  let ["lea", dst] := beforeBracket.trimAscii.toString.splitOn " " | none
  let register := (dst.dropEnd 1).toString
  if !(["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi",
       "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"].contains register) then none
  else return (register, ← ripDisplacement where_)

private def ripOperand (disassembly : String) : Option (Int × Nat) := do
  let [beforeBracket, operand] := disassembly.splitOn "[" | none
  let [where_, _] := operand.splitOn "]" | none
  let displacement ← ripDisplacement where_
  let width ← match ((beforeBracket.trimAscii.toString).splitOn " ").reverse with
    | "ptr" :: "byte" :: _ => some 1
    | "ptr" :: "word" :: _ => some 2
    | "ptr" :: "dword" :: _ => some 4
    | "ptr" :: "qword" :: _ => some 8
    | "ptr" :: "xmmword" :: _ => some 16
    | "ptr" :: "ymmword" :: _ => some 32
    | "ptr" :: "zmmword" :: _ => some 64
    | _ => none
  return (displacement, width)

private def wrap64 (v : Int) : Nat := (v % (2^64 : Int)).toNat

/-- For an instruction with one fixed memory operand, copy exactly that
    operand between its local and live coordinates, not any value that
    happens to look like an address. -/
private def copyOperand (dst src : Expr Native (.array 64 8)) (dstAddr srcAddr width : Nat) :
    Expr Native (.array 64 8) :=
  (List.range width).foldl (fun mem byte =>
    .store 64 8 mem (ipv (dstAddr + byte)) (.select 64 8 src (ipv (srcAddr + byte)))) dst

/-- Object identity is the CAR's verified digest plus the source occurrence.
    Separate copies of an ELF at overlapping static PCs do not share an
    invocation address. The operand semantics still come from the CAR. -/
private def linkLibraryShard (lib : LibraryModel) (acc : NativeEdges)
    (ref : Futamura.Reference.NativeCar.ShardRef)
    (shard : Futamura.Reference.NativeShard.Shard) : IO NativeEdges := do
  let field := Ayxg.QfAbv.JsonCodec.field
  unless ref.image == lib.image && shard.image == lib.image do
    throw (IO.userError s!"{lib.objectName}: wrong CAR image")
  let edges : Array (Futamura.Reference.NativeShard.Edge Native) ←
    if h : shard.context = Native then
      pure (h ▸ shard.edges)
    else throw (IO.userError s!"{lib.objectName}: wrong register context")
  let sites ← shard.occurrences.foldlM (fun (sites :
      Std.HashMap Nat (Nat × Nat × String)) raw => do
    let i ← (← field raw "static_occurrence_id").getNat?
    let origin ← field raw "origin"
    let offset ← (← field origin "object_offset").getNat?
    let bytes ← (← field origin "instruction_bytes").getStr?
    let disassembly ← (← field origin "instruction_identity").getStr?
    unless !sites.contains i && ref.start ≤ offset && offset < ref.stop &&
        bytes.length > 0 && bytes.length % 2 == 0 && bytes.length ≤ 30 do
      throw "invalid library source occurrence"
    return sites.insert i (offset, bytes.length / 2, disassembly)) {}
    |> IO.ofExcept
  let identity := StateUpdate.identity Native
  let (out, terminal, uncovered) ← edges.foldlM (fun (out, terminal, uncovered) e => do
    let some (offset, len, disassembly) := sites[e.site]?
      | throw (IO.userError "library edge has no source occurrence")
    let pc := lib.runtimeBase + offset
    unless lib.mappings.any (fun (start, stop, _) => start ≤ pc && pc < stop) do
      throw (IO.userError s!"{lib.objectName}: instruction is outside the captured mapping")
    let summary ← IO.ofExcept (field e.original "summary")
    let kind ← IO.ofExcept ((field e.target "kind").bind Lean.Json.getStr?)
    if kind != "symbolic" && kind != "address" then
      return (out, terminal + 1, uncovered)
    let mnemonic := (disassembly.splitOn " ").head!
    -- Do not guess about hidden address operands or external effects.
    if (field summary "external_effect").isOk || (disassembly.splitOn "eip").length > 1 ||
        ["syscall", "sysenter", "sysret", "sysexit", "int", "int3", "iret", "iretq",
         "lcall", "ljmp", "xbegin", "xabort", "fnsave", "fsave", "fnstenv", "fstenv"].contains mnemonic then
      return (out, terminal, uncovered + 1)
    let operand := ripOperand disassembly
    let nearCall := mnemonic == "call" || mnemonic == "callq"
    -- Model the explicit RIP-relative operand when it is the sole data-memory
    -- operand. Near calls have the additional stack write handled below.
    let single := ["mov", "movzx", "movsx", "movsxd", "movaps", "movapd", "movups",
      "movdqu", "movdqa", "movsd", "movss", "cmp", "test", "add", "sub", "and",
      "or", "xor", "adc", "sbb", "inc", "dec", "not", "neg", "jmp",
      "jmpq"].contains mnemonic || nearCall
    let lea := leaOperand disassembly
    if (disassembly.splitOn "rip").length > 1 && !(single && operand.isSome || lea.isSome) then
      return (out, terminal, uncovered + 1)
    let localCoords := replaceUpdate (ipv e.source) pcSlot identity
    let (input, operandAddresses) := match operand with
      | none => (localCoords, none)
      | some (displacement, width) =>
        let localAddr := wrap64 (Int.ofNat (e.source + len) + displacement)
        let liveAddr := wrap64 (Int.ofNat (pc + len) + displacement)
        (replaceUpdate (copyOperand memory memory localAddr liveAddr width) ramSlot localCoords,
         some (localAddr, liveAddr, width))
    let old : Subst Native Native := input.toSubst
    let guard := Expr.boolAnd (.eqBv 64 modelPC (ipv pc)) (e.nativeGuard.subst old)
    let extracted ← IO.ofExcept (QemuCombined.patch e.update identity)
    let update := inputView old extracted
    let update ← match lea with
      | none => pure update
      | some (name, displacement) => do
        unless e.update.any (fun item => item.1 == name) do
          throw (IO.userError "RIP-relative LEA does not update its decoded register")
        IO.ofExcept (QemuCombined.patch
          [(name, ⟨.bv 64, ipv (wrap64 (Int.ofNat (pc + len) + displacement))⟩)] update)
    let update := match operandAddresses with
      | none => update
      | some (localAddr, liveAddr, width) =>
        let output := if e.update.any (fun item => item.1 == "mem") then
            copyOperand memory (update.toSubst ramSlot) liveAddr localAddr width
          else memory
        replaceUpdate output ramSlot update
    let successor ← if kind == "address" then do
        let address ← IO.ofExcept ((field e.target "value").bind Lean.Json.getNat?)
        -- A next-address or PC-relative near transfer is in this object's
        -- coordinate even when it leaves the current extraction window.
        let address := (Int.ofNat pc + Int.ofNat address - Int.ofNat e.source) % (2^64 : Int)
        pure (ipv address.toNat)
      else pure (canonicalMainPC (update.toSubst pcSlot))
    let update := replaceUpdate successor pcSlot update
    let update := if nearCall then
        -- Use the resolved target and new stack pointer from the archived
        -- call. Copy only the near-call return word into shared live memory.
        replaceUpdate (ByteMemory.storeLE 7 memory (update.toSubst spSlot)
          (ipv (pc + len))) ramSlot update
      else update
    return (⟨(), some (), ⟨guard, update⟩⟩ :: out, terminal, uncovered))
    ([], acc.terminal, acc.unmodeled + shard.unmodeled.size)
  return ⟨out ++ acc.edges, terminal, uncovered, acc.shards + 1⟩

private def loadLinkedEdges : IO NativeEdges := do
  let main ← QemuCombined.loadEdges d.qemuImage ⟨d.modelPath⟩
  libraryModels.foldlM (fun acc lib =>
    Futamura.Reference.NativeCar.foldSelected ⟨lib.archive⟩ (fun _ => true) acc
      (linkLibraryShard lib)) main

-- ===== End of linked-edge review area.

private def atPC (pc : Nat) : Expr Native .bool := .eqBv 64 modelPC (.bvLit 64 pc)
private def atReturn (pc sp : Nat) : Expr Native .bool :=
  .boolAnd (atPC pc) (.eqBv 64 stackPtr (.bvLit 64 sp))

private def cut (test : Expr Native .bool) : Region Unit Native := ⟨fun _ => test⟩
private def whole : Region Unit Native := cut (.boolLit true)

private def loadIn := cut (atReturn d.loadEntry.pc d.loadEntry.rsp)
private def loadOut := cut (atReturn d.loadExit.pc d.loadExit.rsp)
private def stepIn := cut (atReturn d.stepEntry.pc d.stepEntry.rsp)
private def onThread (tid : Nat) (expr : Expr Native .bool) : Region Nat Native :=
  ⟨fun active => if active == tid then expr else .boolLit false⟩
private def exitExpression (exit : ExitReceipt) : Expr Native .bool :=
  let localTest := exit.checks.foldl (fun predicate (reg, value) =>
    let word := if reg == "rsp" then stackPtr else firstArg
    .boolAnd predicate (.eqBv 64 word (.bvLit 64 value))) (atPC exit.pc)
  (onThread exit.thread localTest).formulaAt exit.thread

private def stepNormalExit : Expr Native .bool := exitExpression d.stepNormal
private def stepNonlocalExit : Expr Native .bool := exitExpression d.stepNonlocal
private def stepOut := cut (.boolOr stepNormalExit stepNonlocalExit)
private def stepHost : QemuStepFsoa.Host Native :=
  QemuStepFsoa.nativeHost (.bvLit 64 d.stepEntry.env) (.boolLit true) (.atom (.boolLit true))

private abbrev LoadSpaces := QemuStepFsoa.loadedMemorySpaces memory
private abbrev StepSpaces := QemuStepFsoa.spaces stepHost
private def memoryEquiv :
    Constraints (LoadSpaces.source ++ LoadSpaces.source) :=
  QemuStepFsoa.loadedMemoryEquivalent memory

private def mkProblem (a : NativeEdges) (spaces : StateSpaces) (h : spaces.source = Native)
    (q : SourceQuotient spaces) (map : LosslessStateMapping spaces q)
    (entry exit : Region Unit spaces.source) (origin : Env spaces.source → Prop)
    (coverage : ∀ s, entry.Holds s → origin s.env → spaces.sourceValid.Holds s.env) :
    Compiler.Problem := by
  let control : Ctx := [⟨"host_pc", .bv 64⟩]
  let pc : SymbolicView Native control := view![modelPC]
  let view : SymbolicView spaces.source control := h.symm ▸ pc
  let edges : List (SymbolicTransition Unit spaces.source) := h.symm ▸ a.edges
  exact {
    spaces := spaces
    quotient := q
    mapping := map
    controlCtx := control
    controlView := view
    region := ⟨fun _ => .boolLit true⟩
    entry := entry
    exit := exit
    entryOrigin := origin
    entryCovered := coverage
    indexedEdges := edges.map (Compiler.IndexedEdge.unindexed view)
  }

private def source (p : Compiler.Problem) :
    System p.source (SymbolicTransition Unit p.source) :=
  { transAt := fun _ => Ayxg.Enumeration.ofList p.edges, edgeSemantics := SymbolicTransition.edgeSemantics }

private def projection (p : Compiler.Problem) (read : Env p.source → Bool × Env p.target) :
    ProjectionSpec Unit (SymbolicTransition Unit p.source) (SymbolicTransition Unit p.source)
      p.source p.source p.source :=
  let obs : Observations p.source (SymbolicTransition Unit p.source) Empty (Bool × Env p.target) :=
    { effect := fun _ _ _ => none
      result := fun s => if Eval.evalBool s.env (p.exit.formulaAt ()) then some (read s.env) else none }
  { Effect := Empty, Result := Bool × Env p.target
    sourceEntry := fun _ => StateUpdate.identity p.source
    sourceObservations := obs, residualObservations := obs }

private def compiledReturnsAt (p : Compiler.Problem) (program : Compiler.Program p)
    (stages : List (Constraints (p.source ++ p.target)))
    (read : Env p.source → Bool × Env p.target) (entry finish : Env p.source)
    (result : Bool × Env p.target) : Prop :=
  ∃ start, p.Boundary entry start ∧
    SilentStar (Compiler.observedSourceStep p stages) (⟨(), entry⟩, start) (⟨(), finish⟩, result.2) ∧
    p.exit.Holds ⟨(), finish⟩ ∧ p.Boundary finish result.2 ∧ read finish = result ∧
    SilentStar (Compiler.targetStep p program) start result.2

private def compiledReturns (p : Compiler.Problem) (program : Compiler.Program p)
    (stages : List (Constraints (p.source ++ p.target)))
    (read : Env p.source → Bool × Env p.target) (entry : Env p.source)
    (result : Bool × Env p.target) : Prop :=
  ∃ finish, compiledReturnsAt p program stages read entry finish result

/-- One result must contain the real FSOA compiler construction, its UTEM
    residual and proof, and agreement with the guest-only program. -/
private structure Operation (p : Compiler.Problem) (read : Env p.source → Bool × Env p.target) where
  program : Compiler.Program p
  stages : List (Constraints (p.source ++ p.target))
  built : Compiler.ProgramBuiltUsing p program stages
  residual : Residual p.source p.source (SymbolicTransition Unit p.source)
  projected : ∃ relation, ProjectionCorrect (projection p read) () (source p) residual relation
  agreement : ∀ input result, p.AtEntry ⟨(), input⟩ →
    (Returns (residualSystem (projection p read) residual)
      (projection p read).residualObservations.result ⟨(), residual.entry.eval input⟩ [] result ↔
      compiledReturns p program stages read input result)

private def successLoad (env : Env Native) : Bool × Env LoadSpaces.target :=
  let error := ByteMemory.loadValue 7 (Eval.eval env memory) (BitVec.ofNat 64 d.loadErrorSlot)
  (error == 0, QemuStepFsoa.loadedMemory memory env)

private def successStep (env : Env Native) : Bool × Env StepSpaces.target :=
  (Eval.evalBool env stepNormalExit, QemuStepFsoa.observe stepHost env)

private def replay (words : Seed) (snap : Snapshot) (base : Env Native) : Env Native :=
  captureMemory snap id (applyObserved words base)

private def returned {p : Compiler.Problem} {read : Env p.source → Bool × Env p.target}
    (op : Operation p read) (entry : Env p.source) (result : Bool × Env p.target) : Prop :=
  Returns (residualSystem (projection p read) op.residual)
    (projection p read).residualObservations.result ⟨(), op.residual.entry.eval entry⟩ [] result

/-- The adapter keeps one shared address space and the existing threads'
    register states. Selecting a thread does not load a new memory image. -/
private structure AdapterState where
  active : Nat
  registers : Nat → Env Native
  shared : Mem 64 8

private def memSlot : Var Native (.array 64 8) := slot[90]

private def AdapterState.envAt (s : AdapterState) (tid : Nat) : Env Native :=
  writeSlot s.shared memSlot (s.registers tid)

private def AdapterState.config (s : AdapterState) : Config Nat Native :=
  ⟨s.active, s.envAt s.active⟩

private def threadCut (tid : Nat) (r : Region Unit Native) : Region Nat Native :=
  ⟨fun active => if active == tid then r.formulaAt () else .boolLit false⟩

private structure AdapterRegion where
  entry : Region Nat Native
  exit : Region Nat Native

private def adapter : AdapterRegion :=
  ⟨threadCut d.loadExit.thread loadOut, threadCut d.stepEntry.thread stepIn⟩

private def adapterThreads : List Nat := d.adapterThreads
private def inThreads : List (Nat × Seed) := d.inThreads
private def outThreads : List (Nat × Seed) := d.outThreads

private def adapterStart (fromLoad unresolved : Env Native) : AdapterState :=
  ⟨d.loadExit.thread, fun tid => if tid == d.loadExit.thread then fromLoad else
    applyObserved ((inThreads.lookup tid).getD []) unresolved, Env.lookup fromLoad memSlot⟩

/-- One existing extracted transition on an existing thread. The other
    threads keep their registers; the selected transition updates shared RAM. -/
private def adapterStep (a : NativeEdges) (s t : AdapterState) : Prop :=
  ∃ tid ∈ adapterThreads, ∃ e ∈ a.edges,
    let input := s.envAt tid
    Eval.evalBool input e.label.guard = true ∧
    let output := e.label.update.eval input
    t = ⟨tid, fun other => if other == tid then output else s.registers other,
      Env.lookup output memSlot⟩

private def beforeAdapterExit (a : NativeEdges) (s t : AdapterState) : Prop :=
  ¬ adapter.exit.Holds s.config ∧ adapterStep a s t

private def reachedCheckpoint (r : Region Nat Native) (words : Seed) (snap : Snapshot)
    (s : AdapterState) : Prop :=
  let live := s.config.env
  r.Holds s.config ∧ applyObserved words live = live ∧
    QemuStepFsoa.loadedMemory memory (replay words snap live) =
      QemuStepFsoa.loadedMemory memory live

/-- The checkpoints validate one path through the adapter. They are not
    transitions and never overwrite an intermediate state. -/
private def runsAdapter (a : NativeEdges) (re rx ve : Snapshot)
    (s t : AdapterState) : Prop :=
  adapter.entry.Holds s.config ∧ adapter.exit.Holds t.config ∧
  ∃ resetIn resetOut vcpuIn,
    SilentStar (beforeAdapterExit a) s resetIn ∧
    reachedCheckpoint
      (threadCut d.adapterResetEntry.thread (cut (atReturn d.adapterResetEntry.pc d.adapterResetEntry.rsp)))
      d.adapterResetEntry.registers re resetIn ∧
    SilentStar (beforeAdapterExit a) resetIn resetOut ∧
    reachedCheckpoint
      (threadCut d.adapterResetExit.thread (cut (atReturn d.adapterResetExit.pc d.adapterResetExit.rsp)))
      d.adapterResetExit.registers rx resetOut ∧
    SilentStar (beforeAdapterExit a) resetOut vcpuIn ∧
    reachedCheckpoint
      (threadCut d.adapterVcpuEntry.thread (cut (atReturn d.adapterVcpuEntry.pc d.adapterVcpuEntry.rsp)))
      d.adapterVcpuEntry.registers ve vcpuIn ∧
    SilentStar (beforeAdapterExit a) vcpuIn t

private def loadFinish (snap : Snapshot) (base : Env Native) : Env Native :=
  captureMemory snap (stackReturns [(d.loadExit.rsp - 8, d.loadExit.pc),
    (d.loadEntry.rsp, d.loadReturn)]) (applyObserved d.loadExit.registers base)

-- The FSOA inputs are shared by the standalone FSOA statement and MUPU.
private structure FsoaInputs (le se : Snapshot) where
  eqLoad : Equivalence (fun a b : ValidSource LoadSpaces =>
    memoryEquiv.Holds (pairEnv a.val b.val))
  loadLoss : (QemuStepFsoa.loadedMemoryMapping memory).RespectsQuotient ⟨memoryEquiv, eqLoad⟩ ∧
    (QemuStepFsoa.loadedMemoryMapping memory).Bijective ⟨memoryEquiv, eqLoad⟩
  loadCoverage : ∀ s, loadIn.Holds s →
    Compiler.initializerImage (loadEntry le) (fun _ => True) s.env →
    LoadSpaces.sourceValid.Holds s.env
  stepBack : QemuStepFsoa.GuestRepresentable stepHost
  stepCoverage : ∀ s, stepIn.Holds s →
    Compiler.initializerImage (stepEntry se) (fun _ => True) s.env →
    StepSpaces.sourceValid.Holds s.env

private def FsoaInputs.load {le se : Snapshot} (b : FsoaInputs le se) (a : NativeEdges) :
    Compiler.Problem :=
  mkProblem a LoadSpaces rfl ⟨memoryEquiv, b.eqLoad⟩
    ⟨QemuStepFsoa.loadedMemoryMapping memory, b.loadLoss⟩ loadIn loadOut
    (Compiler.initializerImage (loadEntry le) (fun _ => True)) b.loadCoverage

private def FsoaInputs.step {le se : Snapshot} (b : FsoaInputs le se) (a : NativeEdges) :
    Compiler.Problem :=
  mkProblem a StepSpaces rfl (QemuStepFsoa.quotient stepHost)
    (QemuStepFsoa.lossless stepHost b.stepBack) stepIn stepOut
    (Compiler.initializerImage (stepEntry se) (fun _ => True)) b.stepCoverage

private def fsoaConstruction (p : Compiler.Problem) : Prop :=
  ∃ (program : Compiler.Program p) (stages : List (Constraints (p.source ++ p.target))),
    Compiler.ProgramBuiltUsing p program stages

private def fsoaProblem (a : NativeEdges) (le se : Snapshot) : Prop :=
  ∃ b : FsoaInputs le se, fsoaConstruction (b.load a) ∧ fsoaConstruction (b.step a)

/-- One matched run: the source finish of Load is the input to the typed
    adapter, and the reached vCPU state is the input to Step. -/
private def problem (a : NativeEdges) (le lx re rx ve se sx : Snapshot) : Prop :=
  ∃ b : FsoaInputs le se,
    let l := b.load a
    let s := b.step a
    ∃ (load : Operation l successLoad) (step : Operation s successStep),
      ∀ loadBase stepBase : Env Native,
        let i := loadEntry le loadBase
        let x := loadFinish lx loadBase
        let observedLoad := successLoad x
        let observedStep := successStep (replay d.stepExit.registers sx stepBase)
        l.AtEntry ⟨(), i⟩ ∧
        observedLoad.1 = true ∧
        compiledReturnsAt l load.program load.stages successLoad i x observedLoad ∧
        returned load i observedLoad ∧
        ∃ finish, runsAdapter a re rx ve (adapterStart x loadBase) finish ∧
          let j := finish.envAt d.stepEntry.thread
          stepEntry se j = j ∧
          (∀ tid ∈ adapterThreads, let thread := finish.envAt tid
            applyObserved ((outThreads.lookup tid).getD []) thread = thread) ∧
          s.AtEntry ⟨(), j⟩ ∧ returned step j observedStep

private def readSnapshot (r : CaptureData) (s : CutReceipt) : IO Snapshot :=
  snapshotMemory ⟨r.qemuElf⟩ ⟨s.core⟩ ⟨s.stack⟩ s.stackBase s.slide s.failed

/-- FSOA for the captured Load and Step, without a MUPU handoff. -/
def readFsoaProblem (receipt : System.FilePath) : IO Prop := do
  let r ← readCapture receipt
  letI : CaptureData := r
  letI : CaptureLayout := r.layout
  do
    let a ← loadLinkedEdges
    let le ← readSnapshot r r.loadEntry
    let se ← readSnapshot r r.stepEntry
    pure (fsoaProblem a le se)

/-- Construct the same challenge from a declared receipt and its artifacts. -/
def readMupuProblem (receipt : System.FilePath) : IO Prop := do
  let r ← readCapture receipt
  letI : CaptureData := r
  letI : CaptureLayout := r.layout
  do
    let a ← loadLinkedEdges
    let le ← readSnapshot r r.loadEntry
    let lx ← readSnapshot r r.loadExit
    let re ← readSnapshot r r.adapterResetEntry
    let rx ← readSnapshot r r.adapterResetExit
    let ve ← readSnapshot r r.adapterVcpuEntry
    let se ← readSnapshot r r.stepEntry
    let sx ← readSnapshot r r.stepExit
    pure (problem a le lx re rx ve se sx)

end QemuCombined.Captured
