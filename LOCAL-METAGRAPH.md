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

## Independent AYXG cache preflight

`ayxg/tools/ci-bazel-root FRESH_ROOT IFRL_CHECKOUT` creates a tiny Bzlmod
root that loads AYXG as `@ayxg`; it has no UFDA dependency. Invoke Bazel in
that directory from the AYXG Nix shell, with a JDK and
`IXYK_NIX_PYTHON_RUNTIME=$IFRL_ANGR_ENVIRONMENT` (the environment input
to IFRL's shared Nix Python toolchain rule). Both roots explicitly choose
that toolchain and Python 3.12. Without it UFDA picked Python 3.14.

Compare `aquery --output=jsonproto 'deps(@ayxg//...)'` using the same
Bazel version, repo environment, Python ZIP setting, execution strategy,
and worker-image property. The helper is
`scripts/compare-action-graphs.py CI_JSON UFDA_JSON`. It compares declared
paths and action descriptors, not remote execution digests.

On Abraxas: both graphs have 4,665 actions. 4,613 descriptors matched,
including all 2,166 LeanModule, 82 PyCompile, and 11 PythonZipper actions.
The 52 differences were SourceSymlinkManifest and SymlinkTree actions;
there were no actions confined to either graph. Results and raw graphs
are in the scratch directory named by `../.checks/latest-ayxg-wrapper`
(`comparison-compact.txt`, `ci-compact.json`, and `ufda-compact.json`).
This does not establish a BuildBuddy hit rate, test-cache parity, or
cross-root parity for the other suite components. No CI files changed.
