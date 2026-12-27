#!/usr/bin/env bash
set -euo pipefail

exec bazel --batch test --jobs=2 --symlink_prefix=/ --lockfile_mode=off \
  --override_module=ifrl="${IFRL_ROOT:?run in the CI shell}" --test_output=errors //...
