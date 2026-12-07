{ config, pkgs, ... }:
let
  tmux-agent-sidebar = pkgs.callPackage ../../../home/tmux/plugins/tmux-agent-sidebar.nix { };
in
{
  imports = [ ./lspmux.nix ];

  services.lspmux.enable = true;

  home.file.".codex/hooks.json".text = import ./codex-hooks.nix {
    inherit pkgs tmux-agent-sidebar;
  };

  programs.tmux.plugins = [
    {
      plugin = tmux-agent-sidebar;
      extraConfig = ''
        set -g @sidebar_auto_create off
      '';
    }
  ];

  home.packages =
    with pkgs;
    let
      polybar' = polybar.override {
        i3Support = true;
        pulseSupport = true;
      };
      themeMode = pkgs.writeShellApplication {
        name = "theme-mode";
        runtimeInputs = [ pkgs.dconf ];
        text = builtins.readFile ./scripts/theme-mode.sh;
      };
    in
    [
      anki
      brightnessctl
      cava
      dex
      fastcompmgr
      feh
      flameshot
      gparted
      killall
      llm-agents.codex
      llm-agents.pi
      llm-agents.pi-acp
      networkmanagerapplet
      orchis-theme
      polybar'
      rofi
      sops
      themeMode
      themechanger
      unstable.proton-vpn
      unstable.proton-vpn-cli
      unstable.qbittorrent
      unstable.veracrypt
      unzip
      uv
      wireguard-tools
      xclip
    ];

  programs.firefox.enable = true;
  programs.firefox.configPath = ".mozilla/firefox";

  gtk = {
    enable = true;
    theme = {
      package = pkgs.orchis-theme;
      name = "Orchis-Purple-Dark";
    };
    gtk4.theme = config.gtk.theme;
    font = {
      name = "Sans Regular";
      size = 16;
    };
    colorScheme = "dark";
  };

  xdg.configFile."autostart/redshift-gtk.desktop".text = ''
    [Desktop Entry]
    Hidden=true
  '';

  services.redshift = {
    enable = true;
    latitude = 51.480158;
    longitude = -2.5158927;
    tray = true;
  };

  xdg.configFile.i3 = {
    source = ../../../home/i3;
    recursive = true;
  };

  xdg.configFile.polybar = {
    source = ../../../home/polybar;
    recursive = true;
  };

  xdg.configFile.rofi = {
    source = ../../../home/rofi;
    recursive = true;
  };

  xdg.configFile.vicinae = {
    source = ../../../home/vicinae;
    recursive = true;
  };

  xdg.configFile."pi/web-search.json" = {
    source = ./pi/web-search.json;
  };

}
