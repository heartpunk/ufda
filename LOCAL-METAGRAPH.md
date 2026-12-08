# UFDA local metagraph

This draft is in the fresh sibling checkouts on Abraxas. From `ufda/`:

    ./suite-bazel query 'somepath(//:semantics, @wruh//Wruh:FreshExtraction)'
    ./suite-bazel query 'somepath(@wruh//extractor:fresh_extract, @ayxg//:z3_sources)'
    ./suite-bazel build --nobuild //:suite

The launcher provides the Nix tools and uses Bazel only once, with UFDA as the
workspace root. UFDA's module chooses the sibling revisions; the one IFRL
checkout supplies the shared dependency rules. IXYK, AYXG, Equanimity, WRUH,
and UTEM still own their own rules and sources. This suite target composes
selected native Bazel targets; it is not every per-repo CI check. The local
Python toolchain uses IFRL's stock runtime for this draft.

UTEM's existing source-owned rules give the Lean path UTEM → WRUH → AYXG.
The extraction target has a separate Python path WRUH → Equanimity → AYXG.
Neither is a subprocess invocation of a sibling build.

Cache preflight: the same standalone AYXG SymbolicStep Lean action had
identical action keys in the CI-shaped reference and standalone draft.
From UFDA, its arguments refer to `external/ayxg+` source and output paths
and the action key differs. Matching the worker image or the IFRL pin
doesn't make that action hit the old cache. No BuildBuddy build was executed.
