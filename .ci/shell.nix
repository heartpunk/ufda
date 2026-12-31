{ system }:
let
  ifrl = builtins.getFlake "github:heartpunk/ifrl/5f67049576962b25e664515a1b1db4b8dc6eeb24";
  pkgs = import ifrl.inputs.nixpkgs {
    inherit system;
    overlays = [ (ifrl.lib.lean4-nix.readToolchainFile {
      toolchain = "${ifrl}/lean-toolchain";
      binary = true;
    }) ];
  };
in pkgs.mkShell {
  packages = [
    pkgs.git pkgs.python3 pkgs.lean pkgs.bazel_9
    (import (ifrl.outPath + "/nix/bazel-ci.nix") { inherit pkgs; })
  ];
  IFRL_ROOT = ifrl.outPath;
}
