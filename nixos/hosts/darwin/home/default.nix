{ config, pkgs, ... }:
{

  programs.nh.darwinFlake = "${config.home.homeDirectory}/dots";

  home.packages = with pkgs.unstable; [
    # devpod-desktop
    adr-tools
    aws-vault
    awscli2
    bashInteractive
    coreutils-prefixed
    devpod
    gh-dash
    google-cloud-sdk
    hiera-eyaml
    pngpaste
    postgresql_16
    postman
    raycast
    slack
  ];

}
