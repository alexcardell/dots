{ config, pkgs, ... }:
let
  shell = pkgs.callPackage ../pkgs/interactive-shell { };
in
{
  home.sessionVariables = {
    # Make Kitty's terminal description available to Darwin rebuilds.
    TERMINFO_DIRS = "${pkgs.kitty.terminfo.outPath}/share/terminfo";
  };

  programs.direnv = {
    enable = true;
    package = pkgs.unstable.direnv;
    nix-direnv.enable = true;
  };

  programs.zsh = {
    enable = true;
    package = shell.zsh;
    dotDir = config.home.homeDirectory;
    sessionVariables.EDITOR = "nvim";
    completionInit = "";

    envExtra =
      let
        baseEnv = builtins.readFile ./zsh/.zshenv;
      in
      baseEnv
      + pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
        ${builtins.readFile ./zsh/.zshenv.darwin}
        export SNYK_TOKEN="${pkgs.lib.removeSuffix "\n" (builtins.readFile ../secrets/snyk-ls-token)}"
      '';

    initContent = ''
      ${builtins.readFile ./zsh/.zshrc}
      source ${shell}/share/interactive-shell/init.zsh

      # Register the Bash-style AWS completer after compinit.
      if (( $+commands[aws_completer] )); then
        autoload -Uz bashcompinit && bashcompinit
        complete -C "''${commands[aws_completer]}" aws
      fi
    '';
  };

  programs.autojump = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.fzf = {
    enable = true;
    package = shell.fzf;
    # Load the bindings from zvm_after_init so vi mode does not overwrite them.
    enableZshIntegration = false;
  };
}
