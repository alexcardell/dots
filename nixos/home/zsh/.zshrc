if [ "${PROFILE}" ]; then
   zmodload zsh/zprof
fi

OS=$(uname)
OS=$OS:l

if [ -z "${ZDOTDIR}" ]; then
  ZDOTDIR="${HOME}/.zsh"
fi

# autoload -U colors && colors

#---------
# History
#
# Only used as a fallback for fzf
#---------
# bindkey "^R" history-incremental-search-backward
# autoload history-search-end
# zle -N history-beginning-search-backward-end history-search-end
# zle -N history-beginning-search-forward-end history-search-end
# bindkey "\e[A" history-beginning-search-backward-end # cursor up
# bindkey "\e[B" history-beginning-search-forward-end # down

#---------
# Options
#---------
setopt autocd
setopt autoparamslash
setopt autopushd
setopt pushdignoredups
setopt pushdsilent
setopt histignorealldups
setopt promptsubst
unsetopt beep

autoload -Uz add-zsh-hook

_sync_metals_mcp() {
  (( $+commands[copilot-sync-metals-mcp.sh] )) || return
  copilot-sync-metals-mcp.sh "$PWD"
}

add-zsh-hook chpwd _sync_metals_mcp
_sync_metals_mcp

#------------
# Completion
#------------
zstyle ':completion:*' menu select
zmodload zsh/complist

# Homebrew completion path
if [ -d /opt/homebrew/share/zsh/site-functions ]; then
  fpath=(/opt/homebrew/share/zsh/site-functions "${fpath[@]}")
fi

COMPLETION_PATH="${ZDOTDIR}/completions"
fpath=("${COMPLETION_PATH}" "${fpath[@]}")

fpath=("$ZDOTDIR/autoloaded" "${fpath[@]}")

autoload -U compinit && compinit

# AWS ships a Bash-style completer. Load Zsh's compatibility layer before
# registering it so fresh login shells do not call an
# undefined `complete` builtin.
if (( $+commands[aws_completer] )); then
  autoload -U bashcompinit && bashcompinit
  complete -C "${commands[aws_completer]}" aws
fi

#--------
# Prompt
#--------
# see man zshexpn/zshmisc for explanations
autoload -Uz vcs_info
zstyle ':vcs_info:*' enable git
zstyle ':vcs_info:*' check-for-changes true
zstyle ':vcs_info:*' stagedstr '%F{green}●%f'
zstyle ':vcs_info:*' unstagedstr '%F{red}●%f'
zstyle ':vcs_info:*' actionformats \
  '%c%u[%F{cyan}%b%f%|%F{red}%a%f]'
zstyle ':vcs_info:*' formats \
  '%c%u[%F{cyan}%b%f]%m'
zstyle ':vcs_info:git*+set-message:*' hooks git-st

function +vi-git-st() {
  local ahead behind
  local -a gitstatus
  ahead=$(git rev-list ${hook_com[branch]}@{upstream}..HEAD 2>/dev/null \
    | wc -l | tr -d '[:space:]')
  (( $ahead )) && gitstatus+=( "+${ahead}" )
  behind=$(git rev-list HEAD..${hook_com[branch]}@{upstream} 2>/dev/null \
    | wc -l | tr -d '[:space:]')
  (( $behind )) && gitstatus+=( "-${behind}" )
  hook_com[misc]+="%F{cyan}${(j:/:)gitstatus}%f"

  if [[ -n $(git ls-files --exclude-standard --others 2> /dev/null) ]]; then
    hook_com[unstaged]+="%F{blue}●%f"
  fi
}

typeset -F SECONDS

preexec() {
  timer=${timer:-$SECONDS}
}

precmd() {
  vcs_info
  if [ $timer ]; then
    timer_value=$(($SECONDS - $timer))
    if (( $timer_value > 0.5 )); then
      timer_show=$(printf "%.3fs" "$timer_value")
    else
      unset timer_show
      unset timer_value
    fi
    unset timer
  fi
}

function () {
  # TODO determine if there is a need for this and $TMUX
  # local TMUX_TERM=$([[ "$TERM" =~ "tmux" ]] && echo tmux)

  if [ -n "${TMUX}" ]; then
    LVL=$(($SHLVL - 1))
  else
    LVL=$SHLVL
  fi

  # {% if arch %}
  # Arch adds a level since we're
  # starting Xserver from the tty
  # LVL=$(($LVL - 1))
  # {% endif %}

  _ZSH_PROMPTARROW=$(printf '%%F{red}%%B>%.0s%%b%%f' {1..$LVL})

  # italic start
  local IT=$'\e[3m'
  # italic end
  local it=$'\e[0m'

  if [ -n "${SSH_CONNECTION}" -a -z "${TMUX}" ]; then
    _ZSH_PROMPT_SSH="%B%F{white}${IT}%n@%m${it}%f%b"
  else
    # rely on tmux ssh status
    _ZSH_PROMPT_SSH=""
  fi

  _ZSH_PROMPT_USER="%F{blue}alex%f"
}

# Virtual environment indicator
function _zsh_venv_prompt() {
  if [ -n "${VIRTUAL_ENV}" ]; then
    echo " %F{yellow}($(basename ${VIRTUAL_ENV}))%f "
  fi
}

# AWS Vault indicator
function _zsh_aws_vault_prompt() {
  if [ -n "${AWS_VAULT}" ]; then
    echo "%F{yellow}aws:${AWS_VAULT}%f "
  fi
}

PROMPT='%(?. .%F{yellow}%B!%b)${_ZSH_PROMPT_SSH}$(_zsh_venv_prompt)${_ZSH_PROMPT_USER} ${_ZSH_PROMPTARROW} '
RPROMPT='$(_zsh_aws_vault_prompt)%F{7}${timer_show} %3~ ${vcs_info_msg_0_}%f'

load_tmuxp() {
  tmuxp load default -s $(basename $(pwd))
}

#---------
# Aliases
#---------
alias :q='exit'
alias cdp='cd $(git rev-parse --show-toplevel 2> /dev/null || echo -n ".")'
alias cl='clear'
alias d='docker'
alias dc='docker compose'
alias g='git'
alias gs='git s'
alias p='podman'
alias pc='podman compose'
alias py='python'
alias r='ranger'
alias t='load_tmuxp'
alias tm='tmux'
alias tms='tmux attach\; choose-tree -Zs'
alias v='nvim'
alias vi='nvim'
alias vim='nvim'
alias y='yarn'

# alias ll='ls --color=auto --group-directories-first -alh'
# alias ls='ls --color=auto --group-directories-first'
# alias open='xdg-open'

# load fzf integration
# zsh-vi-mode causes a clash with the home-manager
# module, so load explicitly
if [[ -z "${NO_COLOR:-}" && " ${FZF_DEFAULT_OPTS:-} " != *" --color=base16 "* ]]; then
  export FZF_DEFAULT_OPTS="--color=base16${FZF_DEFAULT_OPTS:+ $FZF_DEFAULT_OPTS}"
fi

function zvm_after_init() {
  # if [ -n "${commands[fzf-share]}" ]; then
    [ -f "$(fzf-share)/key-bindings.zsh" ] &&  source "$(fzf-share)/key-bindings.zsh"
    [ -f "$(fzf-share)/completion.zsh" ] &&  source "$(fzf-share)/completion.zsh"
    [ -f "${ZDOTDIR}/lib/fzf-git.zsh" ] && source "${ZDOTDIR}/lib/fzf-git.zsh"
  # fi
}

# Autoload custom functions
autoloaded="${ZDOTDIR}/autoloaded"
if [[ -d "${autoloaded}" ]]; then
  for func in $autoloaded/*; do
    autoload -Uz ${func:t}
  done
fi
unset autoloaded

if [ "${PROFILE}" ]; then
    zprof
fi
