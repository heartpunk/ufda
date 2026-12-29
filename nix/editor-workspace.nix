{ root, system ? builtins.currentSystem, editorShell ? null }:
let
  repos = [ "ifrl" "ayxg" "fsoa" "equanimity" "wruh" "ixyk" "utem" "ufda" ];
  checkout = name: builtins.getFlake ("git+file://" + root + "/" + name);
  modules = builtins.listToAttrs (map (name: { inherit name; value = checkout name; }) repos);
  pkgs = modules.ifrl.inputs.nixpkgs.legacyPackages.${system};
  inherit (pkgs) lib;
  # Match UFDA's sibling override for the existing WRUH shell. The checked-in
  # WRUH lock points at an AYXG that predates car-python. No lock is changed.
  wruhInputs = modules.wruh.inputs // { inherit (modules) ayxg; };
  wruh = (import (modules.wruh.outPath + "/flake.nix")).outputs
    (wruhInputs // { self = modules.wruh // wruh; });
  shellFor = name: if name == "ufda" then (if editorShell == null then modules.ufda.devShells.${system}.editor else editorShell)
    else if name == "wruh" then wruh.devShells.${system}.default
    else modules.${name}.devShells.${system}.default;
  shells = builtins.listToAttrs (map (name: { inherit name; value = shellFor name; }) repos);
  moduleEnv = s: let raw = s.drvAttrs; in
    (lib.filterAttrs (name: _: builtins.match "[A-Z][A-Z0-9_]*" name != null) raw) // (raw.env or {});
  envs = lib.mapAttrs (_: moduleEnv) shells;
  keys = lib.unique (lib.concatMap builtins.attrNames (builtins.attrValues envs));
  values = key: lib.unique (map (e: toString e.${key}) (builtins.filter (e: e ? ${key}) (builtins.attrValues envs)));
  conflicting = builtins.filter (key: builtins.length (values key) > 1) keys;
  shared = builtins.listToAttrs (map (key: { name = key; value = builtins.head (values key); })
    (builtins.filter (key: !builtins.elem key conflicting) keys));
  inputPackages = s:
    (s.nativeBuildInputs or []) ++ (s.buildInputs or [])
      ++ (s.propagatedNativeBuildInputs or []) ++ (s.propagatedBuildInputs or []);
  preferredLean = lib.findFirst (p: (p.pname or p.name or "") == "lean")
    (throw "IFRL shell is missing Lean") (inputPackages shells.ifrl);
  loogle = import ./loogle.nix { inherit pkgs; lean = preferredLean; };
  workspaceLoogle = pkgs.writeShellScriptBin "loogle" ''
    set -eu
    root=${lib.escapeShellArg root}
    case "$(pwd -P)/" in
      "$root"/*) ;;
      *) echo "Enter the current UFDA workspace shell." >&2; exit 2 ;;
    esac
    for arg in "$@"; do
      case "$arg" in
        --index-*|--path*) echo "UFDA supplies the import path and in-memory index." >&2; exit 2 ;;
      esac
    done
    export UFDA_LOOGLE_BIN=${loogle}/bin/loogle
    cd "$root/ufda"
    exec bazel run --lockfile_mode=off --show_result=0 //:loogle -- "$@"
  '';
  sharedShell = pkgs.mkShell (shared // {
    inputsFrom = map shellFor repos;
    # The common Bazel toolchain gets first place for shared workspace commands.
    packages = [ preferredLean ];
  });
  scoped = [ "AYXG_FLOATLIB_SOURCE" "AYXG_FLOATLIB_SOURCE_KEY" "ELAN"
    "IFRL_ANGR_ENVIRONMENT" "LAKE" "PYTHONPATH" ];
  emitEnv = env: lib.concatStringsSep "\n"
    (lib.mapAttrsToList (key: value: "export " + key + "=" + lib.escapeShellArg (toString value)) env);
  stage = name: ''
      ${name})
        ${emitEnv (builtins.removeAttrs envs.${name} [ "LAKE" ])}
        project="$cwd"
        cd "$root/${name}" || exit 1
        ${shells.${name}.shellHook or ""}
        cd "$project" || exit 1
        ;;
    '';
  launcher = pkgs.writeShellScript "ufda-scoped-tool" ''
    set -eo pipefail
    root=${lib.escapeShellArg root}
    cwd="$PWD"
    path="$cwd"
    if [[ "''${1:-}" == setup-file && "''${2:-}" == /* ]]; then
      path="$2"
    fi
    selected="''${path#"$root"/}"
    repo="''${selected%%/*}"
    bindir=${lib.escapeShellArg (toString preferredLean + "/bin")}
    unset AYXG_FLOATLIB_SOURCE AYXG_FLOATLIB_SOURCE_KEY ELAN
    case "$repo" in
      ${lib.concatMapStringsSep "\n" stage repos}
    esac
    # Use the already-built Bazel metadata in projects without a Lake file.
    if [[ "''${1:-}" == setup-file && "$path" == "$root/$repo/"* ]]; then
      sourceDir=$(dirname "$path")
      lakeRoot=""
      while [[ "$sourceDir" == "$root/$repo" || "$sourceDir" == "$root/$repo/"* ]]; do
        if [[ -f "$sourceDir/lakefile.lean" || -f "$sourceDir/lakefile.toml" ]]; then
          lakeRoot="$sourceDir"
          break
        fi
        sourceDir=$(dirname "$sourceDir")
      done
      if [[ -n "$lakeRoot" ]]; then
        cd "$lakeRoot"
      else
        bin=$(${pkgs.coreutils}/bin/readlink -f "$root/ufda/bazel-bin")
        case "$bin" in
          */bazel-out/*) execroot="''${bin%%/bazel-out/*}" ;;
          *) echo "No Bazel output tree for UFDA." >&2; exit 1 ;;
        esac
        rel="''${path#"$root/$repo"/}"
        stem="''${rel%.lean}"
        flat="''${stem//\//.}"
        prefix="$bin"
        if [[ "$repo" != ufda ]]; then prefix="$bin/external/$repo+"; fi
        setup="$prefix/$stem.setup.json"
        if [[ ! -r "$setup" ]]; then setup="$prefix/$flat.setup.json"; fi
        if [[ ! -r "$setup" ]]; then
          echo "No shared Bazel Lean setup for $repo/$rel. Build its Lean target first." >&2
          exit 1
        fi
        exec ${pkgs.jq}/bin/jq --arg dir "$execroot" '
          def absolute: if startswith("/") then . else $dir + "/" + . end;
          .importArts |= map_values(map(map(absolute)))
        ' "$setup"
      fi
    fi
    export PATH="$bindir:$PATH"
    exec "$bindir/lake" "$@"
  '';
  dispatch = pkgs.runCommand "ufda-scoped-lean-tools" {} ''
    mkdir -p "$out/bin"
    ln -s ${preferredLean}/bin/lean "$out/bin/lean"
    ln -s ${launcher} "$out/bin/lake"
  '';
  finalShell = (pkgs.mkShell ((builtins.removeAttrs shared scoped) // {
    inputsFrom = map shellFor repos;
    packages = [ dispatch preferredLean workspaceLoogle ];
    IFRL_ANGR_ENVIRONMENT = envs.ifrl.IFRL_ANGR_ENVIRONMENT;
    LAKE = "${dispatch}/bin/lake";
  })).overrideAttrs (_: {
    # Do not run module hooks from the umbrella directory.
    shellHook = ''
      if [[ ! -f /etc/localtime && -r /etc/zoneinfo/UTC ]]; then
        export TZDIR="''${TZDIR:-/etc/zoneinfo}"
        export TZ="''${TZ:-UTC}"
      fi
      export LEAN_SRC_PATH=${lib.escapeShellArg (lib.concatMapStringsSep ":" (name: root + "/" + name) repos + ":" + root + "/mupu:" + root + "/ufda/experiments/handoff")}
    '';
  });

in {
  inherit sharedShell conflicting envs shells finalShell dispatch;
  lean = lib.genAttrs repos (_: preferredLean);
}
