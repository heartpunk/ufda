let
  ifrl = builtins.getFlake "github:heartpunk/ifrl/e976728d8d315092bd9ada34cb7f0c70639ba284";
  pkgs = import ifrl.inputs.nixpkgs {
    system = builtins.currentSystem;
    overlays = [ (ifrl.lib.lean4-nix.readToolchainFile {
      toolchain = "${ifrl}/lean-toolchain";
      binary = true;
    }) ];
  };
in pkgs.writeShellScriptBin "ufda-lean" ''
  export PATH=${pkgs.lean}/bin:$PATH
  exec ${pkgs.bazel_9}/bin/bazel --batch build --jobs=2 --symlink_prefix=/ --lockfile_mode=off \
    --override_module=ifrl=${ifrl} "$@"
''
