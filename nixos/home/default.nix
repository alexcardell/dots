{ config, pkgs, ... }:
{
  imports = [
    ./nvim.nix
    ./zsh.nix
  ];

  manual.html.enable = false;
  manual.manpages.enable = false;
  manual.json.enable = false;

  home.stateVersion = "22.11";

  home.packages =
    with pkgs;
    let
      lsps = with unstable; [
        docker-compose-language-service
        dockerfile-language-server
        jdt-language-server
        kotlin-language-server
        ltex-ls-plus
        lua-language-server
        metals
        nixd
        postgres-language-server
        rust-analyzer
        terraform-ls
        typescript-language-server
        yaml-language-server
      ];
    in
    lsps
    ++ [
      # unstable.bitwarden-desktop
      actionlint
      bitwarden-cli
      bruno-cli
      compose2nix
      coursier
      entr
      fd
      gh
      git
      git-crypt
      git-filter-repo
      gnupg
      jj
      jq
      kitty
      lspmux
      mcp-nixos
      microsandbox
      msbx
      nerd-fonts.sauce-code-pro
      nodejs_22
      openssl
      pre-commit
      ripgrep
      sbt
      shellcheck
      tenv
      unixtools.watch
      unstable.bruno
      unstable.jira-cli-go
      unstable.languagetool-rust
      unstable.scala-cli
      unstable.sloth
      unstable.spr
      vale
      xdg-ninja
      yamllint
      yq-go
      zizmor
      zk
    ];

  programs.java = {
    enable = true;
    package = pkgs.jdk;
  };

  # Do I need this if the agent is enabled in configuration.nix?
  programs.gpg = {
    enable = true;
  };

  # programs.git = {
  #   enable = true;
  #   settings = {};
  # };

  home.file.".gitconfig".source = ./git/.gitconfig;
  home.file.".gitconfig.work".source = ./git/.gitconfig.work;
  home.file.".gitignore".source = ./git/.gitignore-global;

  programs.tmux = {
    enable = true;
    tmuxp.enable = true;

    extraConfig =
      let
        isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
        commonConfig = builtins.readFile ./tmux/.tmux.conf;
        darwinConfig = builtins.readFile ./tmux/.tmux.darwin.conf;
      in
      if isDarwin then darwinConfig + "\n" + commonConfig else commonConfig;
  };

  xdg.configFile.tmuxp = {
    source = ./tmux/tmuxp;
    recursive = true;
  };

  xdg.configFile.tmux-scripts = {
    source = ./tmux/scripts;
    recursive = true;
  };

  programs.htop.enable = true;

  programs.nh.enable = true;

  xdg.configFile.kitty = {
    source = ./kitty;
    recursive = true;
  };

}
