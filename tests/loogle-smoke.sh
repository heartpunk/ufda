#!/usr/bin/env bash
# Run inside the UFDA workspace shell. Check the whole search graph and scoped imports.
set -euo pipefail
cd "$(dirname "$0")/.."
query='Ayxg.QfAbv.QFAbvAdapter.compose, ⊢ _ ↔ _'
expected='Ayxg.QfAbv.QFAbvAdapter.compose_denotes_iff'
if (cd / && loogle --module Ayxg.QfAbv.Step "$query"); then
  echo 'Unexpected success outside the workspace' >&2
  exit 1
fi
if loogle --index-mode write --module Ayxg.QfAbv.Step "$query"; then
  echo 'Unexpected permission to write an index' >&2
  exit 1
fi
loogle --module Ayxg.QfAbv.Step "$query" | grep -F "$expected"
results=$(printf '%s\n' '"IndexedEdge.sourceControl"' '"IndexedEdge.unindexed"' |
  loogle --module Fsoa.Compiler --interactive)
grep -F "Fsoa.Compiler.IndexedEdge.sourceControl" <<<"$results"
grep -F 'Fsoa.Compiler.IndexedEdge.unindexed' <<<"$results"
loogle "Handoff.Interpretation" | grep -F "Handoff.Realizes"

# Detect a disconnected module even if its own package still builds.
# Query project packages explicitly to avoid nested Lake dependency checkouts.
missing=$(bazel query --lockfile_mode=off '
  kind(_module_rule, (
    //experiments/... + @ayxg//:all + @ayxg//Ayxg/... +
    @fsoa//:all + @utem//:all + @utem//Reference/... +
    @mupu//:all + @wruh//Wruh/...
  )) except deps(//:loogle)')
if [[ -n "$missing" ]]; then
  printf 'Lean targets missing from Loogle:\n%s\n' "$missing" >&2
  exit 1
fi
