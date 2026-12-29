#!/usr/bin/env bash
set -euo pipefail

handoff=(
  //experiments/handoff:RideauAyxg
  //experiments/handoff:SoteriaBoundary
  //experiments/handoff:S2eConsistency
  //experiments/handoff:DhyveDirector
  //experiments/handoff:GdbAyxg
  //experiments/handoff:ToolCoordinates
)
if [[ -f experiments/handoff/RV64Observations.lean ]]; then
  handoff+=(//experiments/handoff:RV64Observations)
fi

exec bazel --batch test --jobs=2 --symlink_prefix=/ --lockfile_mode=off \
  --override_module=ifrl="${IFRL_ROOT:?run in the CI shell}" --test_output=errors //... "${handoff[@]}"
