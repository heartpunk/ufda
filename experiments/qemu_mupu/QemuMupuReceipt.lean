import Lean

/-! The wire types shared by the MUPU consumer and the live receipt check. -/
namespace QemuMupuReceipt
open Lean (FromJson Json fromJson?)

set_option maxRecDepth 8192
set_option maxHeartbeats 3000000

abbrev Range := Nat × Nat × Nat × Nat
abbrev RegisterSeed := List (String × Nat × Nat)

/-- Locations and RAM backing geometry read from the matching QEMU/DWARF capture.
    The field names keep offsets for distinct fields from being interchanged. -/
class CaptureLayout where
  addressSpace : Nat
  rangeBytes : Nat
  rangeCount : Nat
  ranges : List Range
  biosLowRow : Range
  biosHighRow : Range
  off_regs_0 : Nat
  off_regs_1 : Nat
  off_regs_2 : Nat
  off_regs_3 : Nat
  off_regs_4 : Nat
  off_regs_5 : Nat
  off_regs_6 : Nat
  off_regs_7 : Nat
  off_regs_8 : Nat
  off_regs_9 : Nat
  off_regs_10 : Nat
  off_regs_11 : Nat
  off_regs_12 : Nat
  off_regs_13 : Nat
  off_regs_14 : Nat
  off_regs_15 : Nat
  off_eip : Nat
  off_xmm_regs_0 : Nat
  off_xmm_regs_1 : Nat
  off_xmm_regs_2 : Nat
  off_xmm_regs_3 : Nat
  off_xmm_regs_4 : Nat
  off_xmm_regs_5 : Nat
  off_xmm_regs_6 : Nat
  off_xmm_regs_7 : Nat
  off_xmm_regs_8 : Nat
  off_xmm_regs_9 : Nat
  off_xmm_regs_10 : Nat
  off_xmm_regs_11 : Nat
  off_xmm_regs_12 : Nat
  off_xmm_regs_13 : Nat
  off_xmm_regs_14 : Nat
  off_xmm_regs_15 : Nat
  off_xmm_regs_16 : Nat
  off_xmm_regs_17 : Nat
  off_xmm_regs_18 : Nat
  off_xmm_regs_19 : Nat
  off_xmm_regs_20 : Nat
  off_xmm_regs_21 : Nat
  off_xmm_regs_22 : Nat
  off_xmm_regs_23 : Nat
  off_xmm_regs_24 : Nat
  off_xmm_regs_25 : Nat
  off_xmm_regs_26 : Nat
  off_xmm_regs_27 : Nat
  off_xmm_regs_28 : Nat
  off_xmm_regs_29 : Nat
  off_xmm_regs_30 : Nat
  off_xmm_regs_31 : Nat
  off_opmask_regs_0 : Nat
  off_opmask_regs_1 : Nat
  off_opmask_regs_2 : Nat
  off_opmask_regs_3 : Nat
  off_opmask_regs_4 : Nat
  off_opmask_regs_5 : Nat
  off_opmask_regs_6 : Nat
  off_opmask_regs_7 : Nat
  off_segs_0_selector : Nat
  off_segs_1_selector : Nat
  off_segs_2_selector : Nat
  off_segs_3_selector : Nat
  off_segs_4_selector : Nat
  off_segs_5_selector : Nat
  off_segs_4_base : Nat
  off_segs_5_base : Nat
  off_cr_0 : Nat
  off_cr_2 : Nat
  off_cr_3 : Nat
  off_cr_4 : Nat
  off_eflags : Nat
  off_df : Nat
  off_mxcsr : Nat
  off_cc_dst : Nat
  off_cc_src : Nat
  off_cc_src2 : Nat
  off_cc_op : Nat
  off_fpregs_0_d_high : Nat
  off_fpregs_0_d_low : Nat
  off_fpregs_1_d_high : Nat
  off_fpregs_1_d_low : Nat
  off_fpregs_2_d_high : Nat
  off_fpregs_2_d_low : Nat
  off_fpregs_3_d_high : Nat
  off_fpregs_3_d_low : Nat
  off_fpregs_4_d_high : Nat
  off_fpregs_4_d_low : Nat
  off_fpregs_5_d_high : Nat
  off_fpregs_5_d_low : Nat
  off_fpregs_6_d_high : Nat
  off_fpregs_6_d_low : Nat
  off_fpregs_7_d_high : Nat
  off_fpregs_7_d_low : Nat
  off_fpstt : Nat
  off_fptags : Nat
  off_fpus : Nat
  off_fpuc : Nat
  off_fpop : Nat
  off_fpcs : Nat
  off_fpds : Nat
  off_fpip : Nat
  off_fpdp : Nat
  off_hflags2 : Nat
  off_int_ctl : Nat
  off_cpu_env : Nat
  off_cpu_apic : Nat
  off_apic_tpr : Nat
  off_apic_vapic : Nat
  off_vapic_tpr : Nat
  off_as_map : Nat
  off_view_count : Nat
  off_view_ranges : Nat
  off_range_mr : Nat
  off_range_offset : Nat
  off_range_start : Nat
  off_range_size : Nat
  off_range_startHi : Nat
  off_range_sizeHi : Nat
  off_mr_ram : Nat
  off_mr_block : Nat
  off_block_host : Nat
  off_block_length : Nat
  off_device_cpu : Nat
  off_machine_ram : Nat
  deriving FromJson

/-- A declared linked-object archive and its file mappings from this live QEMU core. -/
structure LibraryModel where
  objectName : String
  image : String
  archive : String
  runtimeBase : Nat
  mappings : List (Nat × Nat × Nat)
  deriving FromJson

/-- Concrete observations at one stopped cut. Unread bytes are not values. -/
structure CutReceipt where
  pc : Nat
  rsp : Nat
  thread : Nat
  env : Nat
  core : String
  stack : String
  stackBase : Nat
  slide : Nat
  failed : List Nat
  registers : RegisterSeed
  deriving FromJson

/-- A decoded conjunction over the native PC, RSP and RDI, on the selected thread. -/
structure ExitReceipt where
  pc : Nat
  thread : Nat
  checks : List (String × Nat)
  deriving FromJson

/-- Wire format for the single-layer live MUPU evidence. No field contains Lean source. -/
class CaptureData where
  schema : String
  qemuImage : String
  fixtureImage : Option String
  modelPath : String
  qemuElf : String
  layout : CaptureLayout
  libraries : List LibraryModel
  mainExecRanges : List (Nat × Nat)
  loadEntry : CutReceipt
  loadExit : CutReceipt
  adapterResetEntry : CutReceipt
  adapterResetExit : CutReceipt
  adapterVcpuEntry : CutReceipt
  stepEntry : CutReceipt
  stepExit : CutReceipt
  loadReturn : Nat
  loadErrorSlot : Nat
  stepNormal : ExitReceipt
  stepNonlocal : ExitReceipt
  adapterThreads : List Nat
  inThreads : List (Nat × RegisterSeed)
  outThreads : List (Nat × RegisterSeed)
  deriving FromJson

/-- Decode and validate the receipt before any CAR or core is opened. -/
def parseCapture (text : String) : Except String CaptureData := do
  let r : CaptureData ← (Json.parse text).bind fromJson?
  unless r.schema == "ufda-qemu-mupu-evidence-v1" do
    throw "unsupported QEMU MUPU receipt schema"
  let lo := r.layout.biosLowRow
  let hi := r.layout.biosHighRow
  unless lo.2.1 + lo.2.2.1 == 2^20 && hi.2.1 + hi.2.2.1 == 2^32 &&
      lo.2.2 == hi.2.2 && lo.2.2.1 > 0 &&
      r.layout.ranges.contains lo && r.layout.ranges.contains hi do
    throw "inconsistent QEMU BIOS aliases"
  let cuts := [r.loadEntry, r.loadExit, r.adapterResetEntry, r.adapterResetExit,
    r.adapterVcpuEntry, r.stepEntry, r.stepExit]
  unless cuts.all (fun s => s.env == r.stepEntry.env) &&
      r.loadEntry.thread == r.loadExit.thread &&
      r.adapterResetEntry.thread == r.loadExit.thread &&
      r.adapterResetExit.thread == r.loadExit.thread &&
      r.adapterVcpuEntry.thread == r.stepEntry.thread &&
      r.stepExit.thread == r.stepEntry.thread do
    throw "inconsistent QEMU cut bindings"
  for exit in [r.stepNormal, r.stepNonlocal] do
    unless exit.thread == r.stepEntry.thread && exit.checks.all (fun (reg, _) =>
        reg == "rsp" || reg == "rdi") do
      throw "invalid QEMU Step exit predicate"
  return r

def readCapture (receipt : System.FilePath) : IO CaptureData := do
  IO.ofExcept (parseCapture (← IO.FS.readFile receipt))

end QemuMupuReceipt
