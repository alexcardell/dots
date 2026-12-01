{
  writeTextFile,
  zsh,
  fzf,
  zsh-vi-mode,
}:
writeTextFile {
  name = "interactive-shell";
  destination = "/share/interactive-shell/init.zsh";
  passthru = { inherit zsh fzf; };
  text = ''
    ${builtins.readFile ./interactive.zsh}

    # Use the terminal palette for fzf, including in existing Kitty windows.
    if [[ -z "''${NO_COLOR:-}" && " ''${FZF_DEFAULT_OPTS:-} " != *" --color=base16 "* ]]; then
      export FZF_DEFAULT_OPTS="--color=base16''${FZF_DEFAULT_OPTS:+ $FZF_DEFAULT_OPTS}"
    fi

    ZVM_VI_ESCAPE_BINDKEY=jk
    function zvm_after_init() {
      source ${fzf}/share/fzf/key-bindings.zsh
      source ${fzf}/share/fzf/completion.zsh
      source ${./fzf-git.zsh}
    }
    source ${zsh-vi-mode}/share/zsh-vi-mode/zsh-vi-mode.plugin.zsh

    if [[ -n ''${PROFILE:-} ]]; then
      zprof
    fi
  '';
}
