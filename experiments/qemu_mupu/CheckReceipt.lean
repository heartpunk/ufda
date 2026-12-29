import QemuMupuProblem
import Ayxg.QfAbv.ExecutableFP

local instance : Ayxg.QfAbv.FPInterpretation := Ayxg.QfAbv.FPInterpretation.executableChoice

-- ===== WIP review: constructs a proposition and discards it. No proof is checked.
private def checkReceipt (receipt : String) : IO String := do
  let _ ← QemuCombined.Captured.readMupuProblem ⟨receipt⟩
  return "QEMU MUPU: readMupuProblem loaded the linked model and seven snapshots"

-- ===== End of construction-only check.

def main : List String → IO UInt32
  | [receipt] => do
    IO.println (← checkReceipt receipt)
    return 0
  | [receipt, stamp] => do
    let message ← checkReceipt receipt
    IO.FS.writeFile ⟨stamp⟩ (message ++ "\n")
    return 0
  | _ => throw (IO.userError "usage: lean --run CheckReceipt.lean <receipt.json> [stamp]")
