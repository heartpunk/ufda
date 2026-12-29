{
  description = "UFDA suite: pinned component sources and development commands";

  inputs = {
    ixyk.url = "github:heartpunk/ixyk/main";
    wruh.url = "github:heartpunk/wruh/main";
    ayxg.url = "github:heartpunk/ayxg/main";
    utem.url = "github:heartpunk/utem/main";

    # Editor tooling only; do not change any suite source pins.
    editor-lean = {
      # Matches the lean4-nix revision in the shared IFRL toolchain.
      url = "github:heartpunk/lean4-nix/71d7ab05cf5c7048ce8604c9958e60543f9f5f33";
      inputs.nixpkgs.follows = "ayxg/nixpkgs";
    };
  };

  outputs = inputs:
    let
      pins = {
        ixyk = inputs.ixyk.rev;
        wruh = inputs.wruh.rev;
        ayxg = inputs.ayxg.rev;
        utem = inputs.utem.rev;
      };
      sources = builtins.mapAttrs (_: source: toString source) {
        inherit (inputs) ixyk wruh ayxg utem;
      };
      systems = [ "aarch64-darwin" "x86_64-linux" ];
      mkEditorShell = system:
        let
          nixpkgs = inputs.ayxg.inputs.nixpkgs;
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ (inputs.editor-lean.readToolchainFile {
              toolchain = ./lean-toolchain;
              binary = true;
            }) ];
          };
          # Lean FileWorker invokes LAKE setup-file <file> -.
          # Use Bazel’s per-file artifacts, not a second dependency graph.
          bazelSetup = pkgs.writeShellScript "ufda-lean-setup" ''
            if [[ "$1" != setup-file || "$#" -lt 3 ]]; then
              exec ${pkgs.lean}/bin/lake "$@"
            fi
            file=$2
            root=$(dirname "$file")
            while [[ "$root" != / && ! -f "$root/MODULE.bazel" ]]; do root=$(dirname "$root"); done
            if [[ "$root" == / ]]; then exec ${pkgs.lean}/bin/lake "$@"; fi
            rel="''${file#"$root"/}"
            case "$rel" in
              experiments/handoff/RideauAyxg.lean|experiments/handoff/SoteriaBoundary.lean) ;;
              *) exec ${pkgs.lean}/bin/lake "$@" ;;
            esac
            bin=$(${pkgs.coreutils}/bin/readlink -f "$root/bazel-bin")
            case "$bin" in
              */bazel-out/*) execroot="''${bin%%/bazel-out/*}" ;;
              *) echo "Missing UFDA Bazel output tree." >&2; exit 1 ;;
            esac
            setup="$bin/''${rel%.lean}.setup.json"
            if [[ ! -r "$setup" ]]; then
              echo "Missing $setup; build the corresponding //experiments/handoff target." >&2
              exit 1
            fi
            exec ${pkgs.jq}/bin/jq --arg dir "$execroot" '
              def absolute: if startswith("/") then . else $dir + "/" + . end;
              .importArts |= map_values(map(map(absolute)))
            ' "$setup"
          '';
        in pkgs.mkShellNoCC {
          packages = [ pkgs.lean pkgs.buildifier pkgs.nixd ];
          LAKE = toString bazelSetup;
        };

      mkShell = system:
        let
          pkgs = import inputs.ixyk.inputs.nixpkgs { inherit system; };
          lib = pkgs.lib;
          # Each wrapper enters the component's own development shell.
          runner = pkgs.writeShellScriptBin "ufda-component-cli" ''
            exec ${pkgs.bash}/bin/bash ${./scripts/component-cli} "$@"
          '';
          nixNoWriteLock = pkgs.writeShellScriptBin "nix" ''
            if [ "''${1:-}" = run ]; then
              shift
              exec ${pkgs.nix}/bin/nix run --no-write-lock-file "$@"
            fi
            exec ${pkgs.nix}/bin/nix "$@"
          '';
          mkCli = { name, component, mode, target, binaryPath ? "", nixShim ? null }:
            let
              nixShimArg = if nixShim == null then "" else
                "--nix-shim ${lib.escapeShellArg "${nixShim}/bin"}";
            in pkgs.writeShellScriptBin name ''
              exec ${runner}/bin/ufda-component-cli \
                ${lib.escapeShellArg component} \
                ${lib.escapeShellArg pins.${component}} \
                ${lib.escapeShellArg (toString inputs.${component})} \
                ${lib.escapeShellArg pins.${component}} \
                ${lib.escapeShellArg mode} \
                ${lib.escapeShellArg target} \
                ${lib.escapeShellArg binaryPath} \
                ${lib.escapeShellArg "${pkgs.bash}/bin/bash"} \
                ${nixShimArg} \
                -- "$@"
            '';
          componentClis = [
            (mkCli { name = "ixyk-dev-check"; component = "ixyk";
              mode = "component-command"; target = "ixyk-dev-check"; })
            (mkCli { name = "ixyk-golden-check"; component = "ixyk";
              mode = "lake"; target = "ixyk-golden-check"; })
            (mkCli { name = "ixyk-differential-eval"; component = "ixyk";
              mode = "lake"; target = "ixyk-differential-eval"; })
            (mkCli { name = "fuzz_model"; component = "ixyk";
              mode = "bazel-binary"; target = "//extractor:fuzz_model";
              binaryPath = "bazel-bin/extractor/fuzz_model"; })
            (mkCli { name = "extract_model"; component = "ixyk";
              mode = "bazel-binary"; target = "//extractor:extract_model";
              binaryPath = "bazel-bin/extractor/extract_model"; })
            (mkCli { name = "reapi_smoke"; component = "ixyk";
              mode = "python-clean"; target = "tools/reapi_smoke.py";
              nixShim = nixNoWriteLock; })
            (mkCli { name = "wruh-extract"; component = "wruh";
              mode = "wruh-python"; target = "extractor.extract_cli"; })
            (mkCli { name = "wruh-compose"; component = "wruh";
              mode = "wruh-python"; target = "extractor.compose_cli"; })
            (mkCli { name = "bazelw"; component = "wruh";
              mode = "bazel"; target = "scripts/bazelw"; })
          ];
        in pkgs.mkShell ({
          packages = [ pkgs.bash pkgs.nix pkgs.git pkgs.jdk21_headless (if pkgs.stdenv.isLinux then inputs.ayxg.inputs.nixpkgs.legacyPackages.${system}.bazel_9 else pkgs.bazelisk) ] ++ componentClis;
        } // pkgs.lib.optionalAttrs (inputs.ayxg ? packages.${system}.car-python) {
          AYXG_CAR_PYTHON = inputs.ayxg.packages.${system}.car-python;
        });
    in {
      lib = { inherit sources pins; };
      devShells = inputs.ixyk.inputs.nixpkgs.lib.genAttrs systems (system:
        builtins.mapAttrs (name: _: inputs.${name}.devShells.${system}.default) pins
        // { default = mkShell system; editor = mkEditorShell system; ci = import ./.ci/shell.nix { inherit system; }; }
      // inputs.ixyk.inputs.nixpkgs.lib.optionalAttrs (builtins.getEnv "UFDA_WORKSPACE_ROOT" != "") {
        workspace = (import ./nix/editor-workspace.nix {
          root = builtins.getEnv "UFDA_WORKSPACE_ROOT";
          inherit system;
          editorShell = mkEditorShell system;
        }).finalShell;
      });
    };
}
