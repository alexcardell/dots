{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  autoPatchelfHook,
  libcap_ng,
}:
let
  version = "0.8.5";
  sources = {
    x86_64-linux = {
      url = "https://github.com/superradcompany/microsandbox/releases/download/v${version}/microsandbox-linux-x86_64.tar.gz";
      hash = "sha256-LBFIzcItFYoS6CX6WX3aQyNMzlDYYTTtH21qsj9jCis=";
    };
    aarch64-linux = {
      url = "https://github.com/superradcompany/microsandbox/releases/download/v${version}/microsandbox-linux-aarch64.tar.gz";
      hash = "sha256-7NruQXaJjCJ3B2nTRq2HEOubC2iv1kPfG9aimxzqKB0=";
    };
    aarch64-darwin = {
      url = "https://github.com/superradcompany/microsandbox/releases/download/v${version}/microsandbox-darwin-aarch64.tar.gz";
      hash = "sha256-XcBkQWLqh5P55uN8UWIxXXtyfwrb9AGRR/dzTRkf2+k=";
    };
  };
in
stdenv.mkDerivation {
  pname = "microsandbox";
  inherit version;
  src = fetchurl (
    sources.${stdenv.hostPlatform.system}
      or (throw "microsandbox: unsupported platform ${stdenv.hostPlatform.system}")
  );

  nativeBuildInputs = if stdenv.hostPlatform.isLinux then [ autoPatchelfHook ] else [ makeWrapper ];
  buildInputs = lib.optionals stdenv.hostPlatform.isLinux [
    libcap_ng
    stdenv.cc.cc.lib
  ];
  appendRunpaths = lib.optional stdenv.hostPlatform.isLinux "${placeholder "out"}/lib";
  # Stripping the upstream Darwin binary removes its Hypervisor.framework entitlement.
  dontStrip = stdenv.hostPlatform.isDarwin;
  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/lib"
  ''
  + (
    if stdenv.hostPlatform.isLinux then
      ''
        install -m755 msb "$out/bin/msb"
        install -m644 libkrunfw.so.5.6.1 "$out/lib/"
        ln -s libkrunfw.so.5.6.1 "$out/lib/libkrunfw.so.5"
        ln -s libkrunfw.so.5 "$out/lib/libkrunfw.so"
      ''
    else
      ''
        install -Dm755 msb "$out/libexec/msb"
        install -m644 libkrunfw.5.dylib "$out/lib/"
        ln -s libkrunfw.5.dylib "$out/lib/libkrunfw.dylib"
        makeWrapper "$out/libexec/msb" "$out/bin/msb" \
          --prefix DYLD_LIBRARY_PATH : "$out/lib"
      ''
  )
  + ''
    ln -s msb "$out/bin/microsandbox"
    runHook postInstall
  '';

  meta = {
    description = "Self-hostable sandbox for running untrusted code in microVMs";
    homepage = "https://microsandbox.dev/";
    license = lib.licenses.asl20;
    mainProgram = "msb";
    platforms = builtins.attrNames sources;
  };
}
