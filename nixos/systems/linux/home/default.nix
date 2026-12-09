{
  config,
  lib,
  pkgs,
  ...
}:
let
  tmux-agent-sidebar = pkgs.callPackage ../../../home/tmux/plugins/tmux-agent-sidebar.nix { };
  polybar = pkgs.polybar.override {
    i3Support = true;
    pulseSupport = true;
  };
  tmuxPalette =
    mode:
    let
      lines = lib.splitString "\n" (builtins.readFile (../../../home/kitty + "/${mode}-theme.auto.conf"));
      colourSetting =
        line:
        let
          colour = builtins.match "color([0-9]+)[[:space:]]+(#[0-9a-fA-F]{6})[[:space:]]*" line;
        in
        lib.optionalString (colour != null) (
          "set -g pane-colours[${builtins.elemAt colour 0}] '${builtins.elemAt colour 1}'\n"
        );
    in
    pkgs.writeText "tmux-${mode}-palette.conf" (
      "set -gu pane-colours\n" + lib.concatMapStrings colourSetting lines
    );
  themeMode = pkgs.writeShellApplication {
    name = "theme-mode";
    runtimeInputs = [
      pkgs.dconf
      pkgs.systemd
      config.programs.tmux.package
    ];
    text = ''
      tmux_light_palette=${tmuxPalette "light"}
      tmux_dark_palette=${tmuxPalette "dark"}
    '' + builtins.readFile ./scripts/theme-mode.sh;
  };
  startXsettingsd = pkgs.writeShellScript "start-xsettingsd" ''
    config="${pkgs.writeText "dark-xsettingsd.conf" ''
      Net/ThemeName "Orchis-Purple-Dark"
    ''}"
    if [[ "$(${themeMode}/bin/theme-mode current)" == light ]]; then
      config="${pkgs.writeText "light-xsettingsd.conf" ''
        Net/ThemeName "Orchis-Purple"
      ''}"
    fi
    exec ${pkgs.xsettingsd}/bin/xsettingsd -c "$config"
  '';
  themedRofi = pkgs.symlinkJoin {
    name = "themed-rofi";
    paths = [ pkgs.rofi ];
    postBuild = ''
      rm "$out/bin/rofi"
      cp ${pkgs.writeShellScript "rofi" ''
        if [[ "$(${themeMode}/bin/theme-mode current)" == light ]]; then
          theme="''${XDG_CONFIG_HOME:-$HOME/.config}/rofi/colors-light.rasi"
          set -- -theme-str "@import \"$theme\"" "$@"
        fi
        exec ${pkgs.rofi}/bin/rofi "$@"
      ''} "$out/bin/rofi"
    '';
  };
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
  programs.tmux.extraConfig = lib.mkAfter ''
    run-shell -b '${lib.getExe themeMode} sync-tmux "#{socket_path}"'
  '';

  home.packages = with pkgs; [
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
    llm-agents.codex-acp
    llm-agents.pi
    llm-agents.pi-acp
    networkmanagerapplet
    orchis-theme
    polybar
    themedRofi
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
    font = {
      name = "Sans Regular";
      size = 16;
    };
  };

  services.xsettingsd.enable = true;
  systemd.user.services.xsettingsd.Service.ExecStart = lib.mkForce "${startXsettingsd}";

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

  systemd.user.services.polybar = {
    Unit = {
      Description = "Polybar";
      PartOf = [ "graphical-session.target" ];
      Wants = [ "polybar-theme.service" ];
      After = [ "polybar-theme.service" ];
    };
    Service = {
      Environment = "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin";
      # Stop any bar left over from the old i3 launcher.
      ExecStartPre = "-${polybar}/bin/polybar-msg cmd quit";
      ExecStart = "${config.xdg.configHome}/polybar/launch.sh";
      Restart = "on-failure";
    };
  };

  systemd.user.services.polybar-theme = {
    Unit = {
      Description = "Watch desktop appearance for Polybar";
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${lib.getExe themeMode} watch-polybar";
      Restart = "always";
      RestartSec = 1;
    };
  };

  xdg.configFile.rofi = {
    source = ../../../home/rofi;
    recursive = true;
  };

  xdg.configFile."vicinae/defaults.json".source = ../../../home/vicinae/settings.json;
  home.activation.initVicinaeSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    settings=${lib.escapeShellArg "${config.xdg.configHome}/vicinae/settings.json"}
    if [[ ! -e "$settings" && ! -L "$settings" ]]; then
      run install -Dm600 ${pkgs.writeText "vicinae-user-settings.json" (builtins.toJSON {
        imports = [ "defaults.json" ];
      })} "$settings"
    fi
  '';
  xdg.dataFile."vicinae/themes/base16-tomorrow.toml".source =
    ../../../home/vicinae/themes/base16-tomorrow.toml;

  xdg.configFile."pi/web-search.json" = {
    source = ./pi/web-search.json;
  };

}
