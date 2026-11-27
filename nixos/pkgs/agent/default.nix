{
  writeShellApplication,
  git,
  coreutils,
  jq,
  stdenv,
  python3,
  microsandbox,
  guestPkgs,
}:
let
  guestNix = guestPkgs.writeShellScriptBin "nix" ''
    nix=${guestPkgs.nixVersions.stable}/bin/nix
    export NIX_REMOTE=unix:///tmp/agent-nix.sock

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
      script=$("$nix" "''${args[@]}") || exit
      target=$(${guestPkgs.coreutils}/bin/readlink -f -- "$profile") || exit
      roots="$AGENT_DIRENV_CACHE/generations"
      ${guestPkgs.coreutils}/bin/mkdir -p -- "$roots" || exit
      # Register the new generation while nix-direnv's temporary profile still roots it.
      "$nix" --extra-experimental-features nix-command build \
        --out-link "$roots/''${target##*/}" "$target" >&2 || exit
      printf '%s\n' "$script"
    else
      exec "$nix" "''${args[@]}"
    fi
  '';
  direnvrc = guestPkgs.writeText "agent-direnvrc" ''
    source ${guestPkgs.nix-direnv}/share/nix-direnv/direnvrc

    direnv_layout_dir() {
      local hash
      read -r hash _ < <(printf '%s' "$PWD" | sha256sum)
      printf '%s/layouts/%s\n' "$AGENT_DIRENV_CACHE" "$hash"
    }
  '';
  guestRc = guestPkgs.writeText "agent-bashrc" ''
    export PATH=${guestPkgs.lib.makeBinPath [
      guestNix
      guestPkgs.bashInteractive
      guestPkgs.coreutils
      guestPkgs.direnv
      guestPkgs.git
    ]}:/usr/bin:/bin
    export SHELL=${guestPkgs.bashInteractive}/bin/bash
    export NIX_REMOTE=unix:///tmp/agent-nix.sock
    export DIRENV_CONFIG=/tmp/agent-direnv-config
    mkdir -p "$DIRENV_CONFIG"
    ln -sfn ${direnvrc} "$DIRENV_CONFIG/direnvrc"
    eval "$(direnv hook bash)"
  '';
in
writeShellApplication {
  name = "agent";
  runtimeInputs = [
    git
    coreutils
    jq
    python3
    microsandbox
  ];
  text =
    (if stdenv.hostPlatform.isDarwin then "harnesses=(copilot)" else "harnesses=(codex pi)")
    + "\n"
    + ''
      sandbox_helper=${./sandbox.py}
      sandbox_config=${./sandbox.yaml}
      guest_bash=${guestPkgs.bashInteractive}/bin/bash
      guest_nix=${guestPkgs.nixVersions.stable}/bin/nix
      guest_socat=${guestPkgs.socat}/bin/socat
      guest_rc=${guestRc}
    ''
    + builtins.readFile ./agent.sh;
}
