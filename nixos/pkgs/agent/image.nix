{ pkgs }:
let
  alpine = {
    x86_64-linux = {
      arch = "amd64";
      imageDigest = "sha256:9db2934886712d877c932e07249c75a59e6ca27adfbccc05261987a17bef2d63";
      hash = "sha256-1j78oAZq7vBoQT5w7z8cWMe0pbNeqGCFPcEp4NiKNwo=";
    };
    aarch64-linux = {
      arch = "arm64";
      imageDigest = "sha256:e233f2058b0628266762f745a2c17e623b418e0090f47d223909d1f9a7d4367e";
      hash = "sha256-pULQVHKdfaIivD/OS2goeo8BZaSBIYWNLdDYOVGC6D8=";
    };
  };

  base = pkgs.dockerTools.pullImage (
    {
      imageName = "docker.io/library/alpine";
      finalImageName = "alpine";
      finalImageTag = "3.22";
    }
    // alpine.${pkgs.stdenv.hostPlatform.system}
  );
in
pkgs.dockerTools.buildLayeredImage {
  name = "agent-image";
  tag = "3.22";
  fromImage = base;
  compressor = "none";
  includeStorePaths = false;
  extraCommands = ''
    install -Dm644 ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt etc/ssl/certs/ca-certificates.crt
  '';
  config.Cmd = [ "/bin/sh" ];
}
