# Direct GDB expression projection

[Observation evidence and limits](observations/Handoff.md)

[RV64 source and DWARF annotation histories and build receipts](RV64-annotations.md)

The direct projection binds rendered Load and Step conditions and reads
into typed AYXG entry states. Each CAR bundle links to the shared WRUH
graph for GDB and stores the entry, call/return handoffs and result
expressions for each input. A condition yields a Boolean and a read
describes a byte slice.

The four local targets are `//experiments:direct_load_breakpoints`,
`//experiments:direct_load_reads`, `//experiments:direct_step_breakpoints`
and `//experiments:direct_step_reads`. They share `run-direct-projection`,
which uses prepared Lean artifacts, the native CAR codec, monitor inputs
and the GDB graph from the research workspace.

[`GdbDirectProjection.lean`](GdbDirectProjection.lean) checks that the
graph contains edges at the required entry addresses. It tests the ABI
handoffs with synthetic register and memory values and decodes the
generated AYXG expressions before writing the bundle. These checks do
not execute GDB’s parser or evaluator in the graph.

Each residual accepts initialized GDB state: register/stack ABI state with scratch space, lexical block and frame, and the live target and convenience values used by the condition or read.

## Breakpoint process images

Run `capture-gdb-breakpoint-images GDB GDB_DEBUG_DIR FIXTURE_ROOT NEW_OUTPUT_DIR` with the prepared pinned debugger and Load/Step fixtures. The capture script matches the parser's returned expression object to the rendered condition, then saves a GDB core when the breakpoint condition evaluator receives that object. Each mode writes its core files and an `index.jsonl` with the evaluator PC, expression pointer, and lexical scope.

## Sail Load and Step

From the prepared UFDA research checkout, run
`bazel test --repo_env=UFDA_SAIL_BUILD_ROOT --repo_env=UFDA_SAIL_SOURCE --repo_env=UFDA_ROLE_INPUTS --repo_env=UFDA_NATIVE_CAR --test_env=PATH //experiments:sail_projection_test` with the
fleet profile and local Nix shell. Build `//experiments:sail_projection` for
just the artifacts. These local actions assume the research checkout's
prepared Lean dependencies and native CAR codec. The runner uses the
existing fastbuild outputs, so this is not a clean-room build.

* `sail_sites` reads the existing roles.json through the local input
  repository. It checks both source occurrences, ELF identity, DWARF lines,
  and adjacent call/return instructions. The source selection alone cannot
  distinguish the two sides of each call. The original CAR target stays
  attached to the original model. This stage selects no Sail AYXG edges.
* `sail_capture` binds those four offsets to the live image, checks the
  thread and returning frame, and records the expressions at the stops.
  This fixture observes one successful Load and three Step attempts.
  It records raw model fields including the pre-Load values. The ELF and
  options are fixed by the fixture. These fields are not a Load request.
* The four `sail_direct_*` actions run GdbDirectProjection.lean on those
  expressions. Conditions use the captured frame PC. Reads require the
  runtime GDB context, including the bound model and layout information.
  The live debugger and modeled debugger are different builds. Reusing
  expression text establishes no semantic equivalence between them.
* The test compares the handoff samples and decodes every generated
  expression with AYXG's Python codec. It checks the graph link, expression
  identity, text and result shape. It does not execute the GDB residuals,
  recover a Sail-state substitution, or certify a MUPU solution.

The outputs under `bazel-bin/experiments/sail/` are site and capture
receipts, projection inputs and direct GDB CAR bundles. They are inputs to
the annotation work. They do not serialize Web Annotation relationships.

## Local inputs

Set the four repository variables above to absolute paths. The build root
contains build/c_emulator and build/config. The source tree contains
c_emulator and os-boot. The roles directory contains roles.json and
next/aligned/layout.o. The native CAR is the GDB model file.

For the two-argument projection runners, set UFDA_WORKSPACE (suite parent),
UFDA_ARTIFACTS (prepared monitor directory) and UFDA_NATIVE_CAR. Pass each
with --action_env for Bazel. See QemuFsoaProblem.md for the reduced replay.
