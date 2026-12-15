{ pkgs }:
let
  interactiveShell = pkgs.callPackage ../interactive-shell { };
  guestNix = pkgs.writeShellScriptBin "nix" ''
    nix=(${pkgs.nixVersions.stable}/bin/nix --extra-experimental-features "nix-command flakes")
    export NIX_REMOTE=unix:///tmp/agent-nix.sock
    if [[ -n "''${AGENT_NIX_CACHE:-}" ]]; then
      (umask 077; ${pkgs.coreutils}/bin/mkdir -p -- "$AGENT_NIX_CACHE") || exit
      export XDG_CACHE_HOME="$AGENT_NIX_CACHE"
    fi

    profile=
    print_env=false
    args=("$@")
    while (( $# )); do
      case "$1" in
        print-dev-env) print_env=true ;;
        --profile)
          if (( $# > 1 )); then
            profile=$2
            shift
          fi
          ;;
      esac
      shift
    done
    if [[ "$print_env" == true && -n "''${AGENT_DIRENV_CACHE:-}" &&
          "$profile" == "$AGENT_DIRENV_CACHE"/layouts/*/flake-tmp-profile.* ]]; then
      script=$("''${nix[@]}" "''${args[@]}") || exit
      target=$(${pkgs.coreutils}/bin/readlink -f -- "$profile") || exit
      roots="$AGENT_DIRENV_CACHE/generations"
      ${pkgs.coreutils}/bin/mkdir -p -- "$roots" || exit
      # Register the new generation while nix-direnv's temporary profile still roots it.
      "''${nix[@]}" build \
        --out-link "$roots/''${target##*/}" "$target" >&2 || exit
      printf '%s\n' "$script"
    else
      exec "''${nix[@]}" "''${args[@]}"
    fi
  '';
  direnvrc = pkgs.writeText "agent-direnvrc" ''
    source ${pkgs.nix-direnv}/share/nix-direnv/direnvrc

    direnv_layout_dir() {
      local hash
      read -r hash _ < <(printf '%s' "$PWD" | sha256sum)
      printf '%s/layouts/%s\n' "$AGENT_DIRENV_CACHE" "$hash"
    }
  '';
  guestRc = pkgs.writeText "agent-bashrc" ''
    export PATH=${pkgs.lib.makeBinPath [
      guestNix
      pkgs.bashInteractive
      pkgs.coreutils
      pkgs.direnv
      pkgs.git
      pkgs.gh
      pkgs.socat
      pkgs.ripgrep
      pkgs.fd
      pkgs.jq
      pkgs.yq-go
      pkgs.curl
      pkgs.openssh
      pkgs.openssl
      pkgs.less
      pkgs.diffutils
      pkgs.patch
      pkgs.gnutar
      pkgs.unzip
      pkgs.shellcheck
    ]}:/usr/bin:/bin
    export SHELL=${pkgs.bashInteractive}/bin/bash
    export NIX_REMOTE=unix:///tmp/agent-nix.sock
    export DIRENV_CONFIG=/tmp/agent-direnv-config
    mkdir -p "$DIRENV_CONFIG"
    ln -sfn ${direnvrc} "$DIRENV_CONFIG/direnvrc"
    eval "$(direnv hook bash)"
  '';
  guestZsh = pkgs.writeTextDir ".zshrc" ''
    export SHELL=${interactiveShell.zsh}/bin/zsh
    export TERMINFO_DIRS="${pkgs.kitty.terminfo}/share/terminfo:$TERMINFO_DIRS"
    path+=(${pkgs.lib.getBin interactiveShell.zsh}/bin ${pkgs.lib.getBin interactiveShell.fzf}/bin)
    typeset -U path
    alias gs='git status -sb'

    shell_state="$HOME/.agent-shell"
    (umask 077; mkdir -p -- "$shell_state") || return 1
    HISTFILE="$shell_state/history"
    HISTSIZE=10000
    SAVEHIST=10000
    setopt incappendhistory
    ZSH_COMPDUMP="$shell_state/zcompdump-$ZSH_VERSION"
    unset shell_state

    source ${interactiveShell}/share/interactive-shell/init.zsh
    eval "$(direnv hook zsh)"
  '';
in
pkgs.linkFarm "agent-guest" (pkgs.lib.mapAttrsToList (name: path: { inherit name path; }) {
  bash = "${pkgs.bashInteractive}/bin/bash";
  nix = "${pkgs.nixVersions.stable}/bin/nix";
  socat = "${pkgs.socat}/bin/socat";
  bashrc = guestRc;
  zsh = "${interactiveShell.zsh}/bin/zsh";
  zdotdir = guestZsh;
})
