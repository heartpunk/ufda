import Fsoa.Compiler
import Ayxg.QfAbv.ByteMemory

/-! QEMU 10.2.4 Load/Step compiler inputs, from the GDB monitor declarations.
The host PCs use the 0x400000 AYXG image bias, not the native ASLR address.
Memory offsets and widths are from the live comparison receipts.
The source model supplies the validity domain, invocation bindings and edges.
-/

namespace QemuFsoaStatement
open Ayxg.QfAbv Ayxg.LTS.QfAbv Fsoa

/-- The three guest coordinates declared by both GDB monitors. -/
abbrev Guest : Ctx := [⟨"rax", .bv 64⟩, ⟨"rsp", .bv 64⟩, ⟨"cs", .bv 64⟩]
abbrev LoadControl : Ctx := [⟨"host_pc", .bv 64⟩]
abbrev StepControl : Ctx := [⟨"host_pc", .bv 64⟩, ⟨"tci_pointer", .bv 64⟩]

/-- Bind these to expressions in the actual extracted QEMU state. The CPU
environment is the live environment selected by the activation, not a sample
pointer from a process image. -/
structure Host (S : Ctx) where
  pc : Expr S (.bv 64)
  memory : Expr S (.array 64 8)
  qemuEnv : Expr S (.bv 64)
  valid : Constraints S

private def add64 (a : Expr S (.bv 64)) (offset : Nat) : Expr S (.bv 64) :=
  .bvBin .add 64 a (.bvLit 64 offset)

private def rax (h : Host S) : Expr S (.bv 64) :=
  ByteMemory.loadLE 7 h.memory h.qemuEnv

private def rsp (h : Host S) : Expr S (.bv 64) :=
  ByteMemory.loadLE 7 h.memory (add64 h.qemuEnv 32)

private def cs (h : Host S) : Expr S (.bv 64) :=
  .zeroExt 32 32 (ByteMemory.loadLE 3 h.memory (add64 h.qemuEnv 208))

def spaces (h : Host S) : StateSpaces where
  source := S
  target := Guest
  sourceValid := h.valid
  -- The comparison casts an unsigned 32-bit selector to unsigned long long.
  targetValid := .atom (.bvUlt 64 (.var (.there (.there .here))) (.bvLit 64 (2^32)))

def mapping (h : Host S) : StateMapping (spaces h) where
  constraint :=
    .cons (.eqBv 64 ((rax h).rename leftVar) (.var (rightVar S (.here : Var Guest (.bv 64)))))
    (.cons (.eqBv 64 ((rsp h).rename leftVar) (.var (rightVar S (.there .here : Var Guest (.bv 64)))))
    (.atom (.eqBv 64 ((cs h).rename leftVar) (.var (rightVar S (.there (.there .here) : Var Guest (.bv 64)))))))

noncomputable def quotient [FPInterpretation] (h : Host S) : SourceQuotient (spaces h) where
  equivalent :=
    .cons (.eqBv 64 ((rax h).rename leftVar) ((rax h).rename (rightVar S)))
    (.cons (.eqBv 64 ((rsp h).rename leftVar) ((rsp h).rename (rightVar S)))
    (.atom (.eqBv 64 ((cs h).rename leftVar) ((cs h).rename (rightVar S)))))
  equivalence := by sorry

def loadView (h : Host S) : SymbolicView S LoadControl := fun v => by
  cases v with
  | here => exact h.pc
  | there v => nomatch v

def stepView (h : Host S) (r12 : Expr S (.bv 64)) : SymbolicView S StepControl := fun v => by
  cases v with
  | here => exact h.pc
  | there v =>
    cases v with
    | here => exact r12
    | there v => nomatch v

/-- These inputs are the projected predicates of the existing Load monitor,
including its activation and checkpoint state, in the supplied source context.
The cut PCs below are ELF symbol addresses plus the pinned AYXG image bias. -/
structure LoadSelectors (S : Ctx) where
  active : Expr S .bool
  elfEntryCondition : Expr S .bool
  guestExitCondition : Expr S .bool

private def atPC (h : Host S) (pc : Nat) : Expr S .bool := .eqBv 64 h.pc (.bvLit 64 pc)

noncomputable def load [FPInterpretation] (h : Host S) (g : LoadSelectors S)
    (edges : List (Compiler.IndexedEdge S LoadControl (loadView h))) : Compiler.Problem where
  spaces := spaces h
  quotient := quotient h
  mapping := ⟨mapping h, by sorry⟩
  controlCtx := LoadControl
  controlView := loadView h
  region := ⟨fun _ => g.active⟩
  entry := ⟨fun _ => .boolAnd g.active (.boolAnd (atPC h 0x7ea840) g.elfEntryCondition)⟩
  exit := ⟨fun _ => .boolAnd g.active (.boolAnd (atPC h 0xa4d030) g.guestExitCondition)⟩
  entryCovered := by sorry
  indexedEdges := edges

/-- Values made available by the original Step monitor's activation and entry
bindings. The dispatch frame is matched at exit, not required of intermediate
callee states. The active region is the selected invocation. -/
structure StepBindings (S : Ctx) where
  active : Expr S .bool
  r12 : Expr S (.bv 64)
  rbp : Expr S (.bv 64)
  thread : Expr S (.bv 64)
  savedThread : Expr S (.bv 64)
  savedFrame : Expr S (.bv 64)
  tciCode : Expr S (.bv 64)

private def stepCut (h : Host S) (g : StepBindings S) (offset : Nat) : Expr S .bool :=
  let frameEnv := ByteMemory.loadLE 7 h.memory (.bvBin .sub 64 g.rbp (.bvLit 64 0x590))
  .boolAnd g.active (.boolAnd (atPC h 0xa48d70)
    (.boolAnd (.eqBv 64 g.thread g.savedThread)
      (.boolAnd (.eqBv 64 frameEnv h.qemuEnv) (.eqBv 64 g.r12 (add64 g.tciCode offset)))))

noncomputable def step [FPInterpretation] (h : Host S) (g : StepBindings S)
    (edges : List (Compiler.IndexedEdge S StepControl (stepView h g.r12))) : Compiler.Problem where
  spaces := spaces h
  quotient := quotient h
  mapping := ⟨mapping h, by sorry⟩
  controlCtx := StepControl
  controlView := stepView h g.r12
  region := ⟨fun _ => g.active⟩
  entry := ⟨fun _ => stepCut h g 0x24⟩
  exit := ⟨fun _ => .boolAnd (stepCut h g 0x3c) (.eqBv 64 g.rbp g.savedFrame)⟩
  entryCovered := by sorry
  indexedEdges := edges

end QemuFsoaStatement
