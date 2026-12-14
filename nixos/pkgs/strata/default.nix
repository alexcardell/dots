{
  lib,
  stdenvNoCC,
  fetchurl,
  buildFHSEnv,
}:

let
  build = "0.1.79";
  version = "0.2.30";
  terminal = stdenvNoCC.mkDerivation {
    pname = "strata-terminal";
    inherit version;

    src = fetchurl {
      url = "https://github.com/Niko1221/Strata/releases/download/v${version}/strata-control-${build}-linux-x86_64.tar.gz";
      hash = "sha256-9kcS0vmY4rvCJNeVju/3POiZISbQDsmmTUOl2otCSZc=";
    };

    dontUnpack = true;
    dontFixup = true;
    installPhase = ''
      mkdir -p "$out"
      tar -xzf "$src" -C "$out"
    '';
  };
in
# Both the bundled Python and GPU engines fetched later by launch expect FHS paths.
buildFHSEnv {
  pname = "strata";
  inherit version;
  targetPkgs = pkgs: with pkgs; [
    stdenv.cc.cc.lib
    zlib
    pciutils
  ];
  runScript = "${terminal}/bin/strata";

  meta = {
    description = "Strata Terminal for running local mixture-of-experts models";
    homepage = "https://github.com/Niko1221/Strata";
    mainProgram = "strata";
    platforms = [ "x86_64-linux" ];
  };
}
