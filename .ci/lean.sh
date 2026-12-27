#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Each project source needs a same-stem lean_module in its directory.
# Keep the smoke explicit so an empty source tree cannot pass.
targets=(//tests/lean:Smoke)
sources=$(git ls-files --cached -- '*.lean')
while IFS= read -r src; do
  [[ -n "$src" && "$src" != tests/lean/Smoke.lean ]] || continue
  dir=$(dirname "$src")
  [[ "$dir" != . ]] || dir=""
  targets+=("//${dir}:$(basename "$src" .lean)")
done <<< "$sources"

exec bazel --batch build --jobs=2 --symlink_prefix=/ --lockfile_mode=off \
  --override_module=ifrl="${IFRL_ROOT:?run in the CI shell}" "${targets[@]}"
