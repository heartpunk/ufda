import Lean

/-- IFRL's runner supplies the Bazel runfiles and the pinned compiler. -/
def main (args : List String) : IO UInt32 := do
  let some loogle ← IO.getEnv "UFDA_LOOGLE_BIN" | throw <| IO.userError "Use the UFDA workspace shell"
  let some imports ← IO.getEnv "LEAN_PATH" | throw <| IO.userError "Missing Bazel Lean runfiles"
  let stdlib ← Lean.getLibDir (← Lean.findSysroot)
  let args := if args.contains "--module" then args else "--module" :: "UfdaSearch" :: args
  let child ← IO.Process.spawn {
    cmd := loogle
    args := #["--index-mode", "none", "--path", imports, "--path", stdlib.toString] ++ args.toArray
  }
  child.wait
