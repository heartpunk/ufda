# UFDA sibling workspace

To create an isolated workspace from a committed UFDA checkout:

```sh
./scripts/new-workspace ~/workspaces/ufda-next
cd ~/workspaces/ufda-next/ufda
./suite-bazel query 'somepath(@utem//:FirstFutamura, @ayxg//Ayxg/LTS/QfAbv:SymbolicStep)'
./suite-bazel build --nobuild //:suite
```

The destination must not exist. Git and Bash are needed to create it; its builds
use the existing Linux/Nix toolchains. By default, dependency checkouts use the
heartpunk GitHub repositories over SSH. Set `UFDA_WORKSPACE_REMOTE_BASE` to a
different Git URL prefix if needed, e.g. `https://github.com/heartpunk` for HTTPS.
A failed creation leaves its partial directory for inspection, without touching
existing checkouts. The UFDA clone uses the invoking checkout's committed HEAD.

`scripts/workspace-pins.tsv` pins upstream base commits and expected Git trees.
The small, reviewable patches alongside it reproduce not-yet-upstreamed
changes; each is committed locally with a deterministic revision. WRUH starts
at the pinned sparse-CAR stack and its overlay reproduces the checked tree
after rebasing on main; the template does not recreate that stack's individual
rebased commit IDs. This lets the UFDA PR instantiate without pushing any
other repo. `STARTING-PINS` records the resulting commits and trees. There are
no pushes, CI changes, or lockfile writes during instantiation.

## One graph

UFDA's root `MODULE.bazel` uses `local_path_override` to resolve the sibling
checkouts, and `BUILD.bazel` composes source-owned targets into `//:suite` and
`//:semantics`. IFRL owns the shared dependencies and Python toolchain.
The launcher enters the component Nix environments but invokes Bazel only
once, from UFDA; the suite does not shell out to other Bazel builds. The suite
targets are build roots, not a replacement for every per-repo CI test.
Nix flake inputs are redirected to those same sibling Git checkouts by
`scripts/workspace-dev`; commit changes locally before expecting a Nix flake
input to pick them up.

## Cache and current status

To use BuildBuddy remote caching with execution on the local Linux machine:

```sh
BUILDBUDDY_AUTH_RC="$HOME/.config/bazel/fleet-buildbuddy.bazelrc" \
  ./suite-bazel --buildbuddy build --keep_going //:suite
```

The launcher uses the sibling IFRL profile and its pinned worker platform
property. Attic is separate and supplies Nix artifacts. The Abraxas prototype
reused old IFRL-managed dependencies and both newly warmed AYXG compile
actions in a full graph run. Existing standalone compile keys can change when
a repo becomes external. The independent AYXG wrapper in its workspace overlay
can align its future cache keys with UFDA without depending on UFDA; this PR
does not change hosted CI.

Graph analysis is the smoke check; a full build of the pinned prototype stops
at `Wruh.FreshExtraction` because Lean cannot resolve `FloatLib`. This template
does not include a separate fix for that.
