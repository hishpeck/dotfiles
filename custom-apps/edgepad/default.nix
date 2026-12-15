{
  pkgs ? import <nixpkgs> { },
}:

# Static musl release binary; replaces the edgepad flake's from-source Rust build.
pkgs.stdenvNoCC.mkDerivation rec {
  pname = "edgepad";
  version = "0.4.2";

  src = pkgs.fetchurl {
    url = "https://github.com/assembledev/edgepad/releases/download/v${version}/edgepad-x86_64-unknown-linux-musl";
    hash = "sha256-E6+q1iS0Add4+zV/j1tIjiEmfoNoGMim4sEiL6wgY/g=";
  };

  dontUnpack = true;
  installPhase = "install -Dm755 $src $out/bin/edgepad";

  meta = {
    description = "Touchpad edge sliders";
    mainProgram = "edgepad";
    platforms = [ "x86_64-linux" ];
  };
}
