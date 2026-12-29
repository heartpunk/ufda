# Extend the full IFRL worker with the capture catalog's pinned runtime.
# The QEMU ELF, GDB executable, and firmware are still declared in Bazel.
{ pkgs
, baseImage
, runtimePaths ? builtins.fromJSON (builtins.readFile ./runtime-paths.json)
}:
let
  runtime = pkgs.linkFarm "qemu-capture-runtime" (
    map (path: {
      name = "share/ufda-qemu-runtime/" + baseNameOf path;
      path = builtins.storePath path;
    }) runtimePaths
  );
in
pkgs.dockerTools.buildLayeredImage {
  name = "ufda-qemu-capture-worker";
  tag = "runtime";
  fromImage = baseImage;
  maxLayers = 110;
  contents = [ runtime ];
  config = {
    Env = [ "PATH=/bin:/usr/bin" ];
    Cmd = [ "/bin/bash" ];
  };
}
