OS=$(uname)
OS=$OS:l

autoload -Uz add-zsh-hook
_sync_metals_mcp() {
  (( $+commands[copilot-sync-metals-mcp.sh] )) || return
  copilot-sync-metals-mcp.sh "$PWD"
}

add-zsh-hook chpwd _sync_metals_mcp
_sync_metals_mcp

if [ -d /opt/homebrew/share/zsh/site-functions ]; then
  fpath=(/opt/homebrew/share/zsh/site-functions "${fpath[@]}")
fi
host_zsh_dir=${ZDOTDIR:-$HOME/.zsh}
fpath=("$host_zsh_dir/autoloaded" "$host_zsh_dir/completions" "${fpath[@]}")
for func in "$host_zsh_dir"/autoloaded/*(N); do
  autoload -Uz ${func:t}
done
unset host_zsh_dir func

load_tmuxp() {
  tmuxp load default -s $(basename $(pwd))
}

alias d='docker'
alias dc='docker compose'
alias gs='git s'
alias p='podman'
alias pc='podman compose'
alias r='ranger'
alias t='load_tmuxp'
alias tm='tmux'
alias tms='tmux attach\; choose-tree -Zs'
alias v='nvim'
alias vi='nvim'
alias vim='nvim'
alias y='yarn'

fd() {
  local dir
  dir=$(find ${1:-.} -path '*/\.*' -prune -o -type d -print 2> /dev/null | fzf --layout=reverse --height=40% +m)
  pushd "${dir}"
}

fo() {
  local out file key
  IFS=$'\n' out=($(fzf-tmux --query="$1" --exit-0 --expect=ctrl-o,ctrl-e))
  key=$(head -1 <<< "$out")
  file=$(head -2 <<< "$out" | tail -1)
  if [ -n "$file" ]; then
    [ "$key" = ctrl-o ] && open "$file" || ${EDITOR:-vim} "$file"
  fi
}
