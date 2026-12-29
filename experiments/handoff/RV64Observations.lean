module

public import ToolCoordinates
public import Fsoa.SymbolicRelation
-- The duplicate-name check reduces the decimal suffixes of x1 through x31.
import all Init.Data.Repr

/-! Review draft. This is an observation vocabulary for one selected RV64 hart.
    Each context below fixes the requested fields before looking at any backend.
    It is not a transition system or a claim of sufficient state for replay. -/
namespace Ufda.RV64
open Ayxg.QfAbv Fsoa Handoff

@[expose] public section

def words (names : List String) : Ctx :=
  names.map fun n => ⟨n, .bv 64⟩

/-- The current architectural PC at the specified cut. x0 has no storage slot. -/
def integer : Ctx :=
  words ("pc" :: (List.range 31).map fun i => s!"x{i+1}")

/-- Effective XLEN in bits (32 or 64), and normalized privilege encoding
    U=0, S=1, M=3. Virtualization, when requested, is a separate observation. -/
def mode : Ctx := [⟨"xlenBits", .bv 8⟩, ⟨"priv", .bv 2⟩]

/-- Raw architectural CSR bit patterns in the RV64 view. No implicit mask. -/
def machine : Ctx := words ["mepc", "mcause", "mtvec", "mstatus"]

/-- Shared first request. 38 stored fields; x0 is the 39th observation. -/
def scalar : Ctx := integer ++ mode ++ machine

/-- Separate request groups. Record unavailable observations explicitly.
    These are not independent pieces of storage to concatenate indiscriminately. -/
def translation : Ctx := words ["satp", "sepc", "scause", "stval", "stvec",
  "mtval", "medeleg", "mideleg", "mip", "mie", "misa"]
def virtualization : Ctx := [⟨"virtualized", .bool⟩]
def floatD : Ctx :=
  words ((List.range 32).map fun i => s!"f{i}") ++ [⟨"fcsr", .bv 32⟩]

/-- Byte observations at guest physical addresses. A false validity bit means
    the value is unspecified. Only compare bytes valid on both sides after
    checking required coverage. MMIO accesses are events, not RAM samples. -/
def ram : Ctx := [⟨"ram.covered", .array 64 1⟩, ⟨"ram.bytes", .array 64 8⟩]

/-- Expose x0 to consumers without asking a backend to choose its value. -/
def withZero {H : Ctx} (v : SymbolicView H scalar) :
    SymbolicView H (⟨"x0", .bv 64⟩ :: scalar) :=
  SymbolicView.cons (.bvLit 64 0) v

/-- One normalized capture for one bound invocation at one phase. The context
    retains which debugger observation supplied each value. Multiple candidate
    probes and raw values stay in their respective annotations. -/
abbrev Sample (Context : Type) (G : Ctx) :=
  Gdb.Capture Context (Slot G) (fun field => Denote field.1)

/-- Demand for a field is independent of success at locating its expression.
    This is a lookup over projected expressions, never a debugger evaluator. -/
abbrev Readings (H G : Ctx) :=
  ∀ {s : TermSort}, Var G s → Option (Expr H s)

/-- Assemble exactly the requested view. No defaults and no dropping a slot.
    The consumer still needs the domain and mapping obligations of FSOA. -/
def assemble {H : Ctx} : {G : Ctx} → Readings H G → Option (SymbolicView H G)
  | [], _ => some SymbolicView.nil
  | _ :: _, r => do
    let h ← r .here
    let t ← assemble (fun v => r (.there v))
    return SymbolicView.cons h t

/-- On every successful assembly each expression is precisely the supplied one. -/
theorem assembled {H G : Ctx} (r : Readings H G) (v : SymbolicView H G)
    (ok : assemble r = some (@v)) {s : TermSort} (i : Var G s) :
    r i = some (v i) := by
  induction G generalizing s with
  | nil => nomatch i
  | cons d rest ih =>
    cases h : r .here with
    | none => simp [assemble, h] at ok
    | some head =>
      cases t : assemble (H := H) (G := rest) (fun j => r (.there j)) with
      | none => simp [assemble, h, t] at ok
      | some tail =>
        simp [assemble, h, t] at ok
        subst v
        cases i with
        | here => exact h
        | there j => exact ih (fun k => r (.there k)) tail t j

/-- A complete source of readings assembles back to the very same view. -/
theorem complete {H G : Ctx} (v : SymbolicView H G) :
    assemble (H := H) (G := G) (fun i => some (v i)) = some (@v) := by
  induction G with
  | nil =>
    change some (α := SymbolicView H []) SymbolicView.nil = some (@v)
    congr 1
    funext s i
    nomatch i
  | cons d rest ih =>
    let tail : SymbolicView H rest := fun i => v (.there i)
    have h : assemble (H := H) (G := rest) (fun j => some (v (.there j))) = some (@tail) := ih tail
    simp only [assemble, h]
    change some (α := SymbolicView H (d :: rest)) (SymbolicView.cons (v .here) tail) = some (@v)
    congr 1
    funext s i
    cases i <;> rfl

end

example : scalar.length = 38 := by decide
example : (scalar.map Decl.name).Nodup := by decide

-- Two same-sort fields. Having PC alone must not synthesize the other.
private def pcOnly : Readings [] [⟨"pc", .bv 64⟩, ⟨"x1", .bv 64⟩]
  | _, .here => some (.bvLit 64 8)
  | _, .there _ => none

example : assemble pcOnly = none := rfl
example : (assemble (H := scalar) (G := scalar) (fun i => some (.var i))).isSome = true := by
  rfl

end Ufda.RV64
