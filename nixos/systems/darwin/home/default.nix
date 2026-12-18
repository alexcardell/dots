{
  config,
  lib,
  pkgs,
  ...
}:
let
  tmuxPalette = import ../../../home/tmux/kitty-palette.nix { inherit lib pkgs; };
  lightPalette = tmuxPalette "light";
  darkPalette = tmuxPalette "dark";
in
{
  home.packages = with pkgs; [
    llm-agents.copilot-cli
    sketchybar
    sketchybar-app-font
  ];

  programs.tmux.extraConfig = lib.mkAfter ''
    source-file -F '#{?#{==:#{client_theme},light},${lightPalette},${darkPalette}}'
    set-hook -g client-light-theme { source-file "${lightPalette}" }
    set-hook -g client-dark-theme { source-file "${darkPalette}" }
  '';

  launchd.agents.lspmux = {
    enable = true;
    config = {
      Label = "org.alexcard.lspmux";
      ProgramArguments = [
        "${pkgs.lspmux}/bin/lspmux"
        "server"
      ];
      EnvironmentVariables.HOME = config.home.homeDirectory;
      RunAtLoad = true;
      KeepAlive = true;
      ProcessType = "Background";
    };
  };

  home.file."Library/Application Support/lspmux/config.toml".text = ''
    listen = ["127.0.0.1", 27631]
    connect = ["127.0.0.1", 27631]
  '';

  home.file.".local/bin/copilot-sync-metals-mcp.sh" = {
    source = ./scripts/copilot-sync-metals-mcp.sh;
    executable = true;
  };

}
