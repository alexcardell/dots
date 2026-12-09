{ config, pkgs, ... }:
let
  shell = pkgs.callPackage ../pkgs/interactive-shell { };
  msbCompletion = pkgs.runCommand "msb-zsh-completion" { nativeBuildInputs = [ pkgs.microsandbox ]; } ''
    mkdir -p "$out/share/zsh/site-functions"
    msb completion zsh > msb-completion.zsh
    # Preserve backend flags before the generated completer shifts the command words.
    sed -E \
      -e 's/^_msb\(\) \{$/&\n    local -a msb_words=("''${words[@]:0:$(( CURRENT - 1 ))}")/' \
      -e 's/((name|names|source|sandbox) -- (Sandbox(\(es\))? (name|to )|Source sandbox name|Positional sandbox name|Owning sandbox)[^:]*):_default/\1:_msb_sandbox_names/' \
      -e 's/(--sandbox=\[[^]]*\]:SANDBOX):_default/\1:_msb_sandbox_names/' \
      msb-completion.zsh > "$out/share/zsh/site-functions/_msb"
  '';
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
      fpath=(${msbCompletion}/share/zsh/site-functions "''${fpath[@]}")
      _msb_sandbox_names() {
        local names
        local -a backend
        if (( ''${msb_words[(Ie)--local]} )); then
          backend=(--local)
        elif (( ''${msb_words[(Ie)--remote]} )); then
          backend=(--remote)
        fi
        names=$(command msb "''${backend[@]}" list --quiet 2>/dev/null) || return 1
        [[ -n "$names" ]] && compadd -- "''${(@f)names}"
      }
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
