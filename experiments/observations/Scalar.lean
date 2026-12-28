import Lean
import RV64Observations

def main : IO Unit := do
  let slots ← Ufda.RV64.scalar.mapM fun d => do
    let .bv width := d.sort | throw (IO.userError s!"expected a bit vector at {d.name}")
    pure (d.name, width)
  IO.println (Lean.toJson slots).compress
