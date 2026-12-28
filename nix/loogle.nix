{ pkgs, lean }:
pkgs.stdenv.mkDerivation {
  pname = "ufda-loogle";
  version = "unstable-9f11169";
  src = pkgs.fetchzip {
    url = "https://codeload.github.com/nomeata/loogle/tar.gz/9f11169aaebf1ed1e7dcc4077f2aafe0fcf66fd0";
    extension = "tar.gz";
    sha256 = "07d2k4a33idwjl7bk3p88lycipkpxda0zqlg4qa40y0s4zyyir0s";
  };
  nativeBuildInputs = [ lean ];
  buildPhase = ''
    export HOME="$TMPDIR" LEAN_NUM_THREADS="$NIX_BUILD_CORES"
    cp -f ${../lean-toolchain} lean-toolchain
    lake build loogle
  '';
  installPhase = ''
    install -Dm755 .lake/build/bin/loogle "$out/bin/loogle"
  '';
}
