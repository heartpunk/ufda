#!/usr/bin/env bash
set -euo pipefail

exec ifrl-bazel --batch test --nobuild_tests_only --jobs=2 --symlink_prefix=/ --lockfile_mode=error \
  --override_module=ifrl="${IFRL_ROOT:?run in the CI shell}" //...
