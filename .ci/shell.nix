{ system }:
let
  ifrl = builtins.getFlake "github:heartpunk/ifrl/e976728d8d315092bd9ada34cb7f0c70639ba284";
  pkgs = import ifrl.inputs.nixpkgs {
    inherit system;
    overlays = [ (ifrl.lib.lean4-nix.readToolchainFile {
      toolchain = "${ifrl}/lean-toolchain";
      binary = true;
    }) ];
  };
in pkgs.mkShell {
  packages = [ pkgs.git pkgs.python312 pkgs.lean pkgs.bazel_9 ];
  IFRL_ROOT = ifrl.outPath;
}
