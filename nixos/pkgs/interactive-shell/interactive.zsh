if [ "${PROFILE}" ]; then
   zmodload zsh/zprof
fi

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
#------------
# Completion
#------------
zstyle ':completion:*' menu select
zmodload zsh/complist
autoload -Uz compinit
compinit -d "${ZSH_COMPDUMP:-${ZDOTDIR:-$HOME}/.zcompdump}"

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

  # Mark the italic control sequences as zero-width for ZLE.
  local IT=$'%{\e[3m%}'
  local it=$'%{\e[23m%}'

  _ZSH_PROMPT_SANDBOX=
  if [[ "${AGENT_SANDBOX:-}" == 1 ]]; then
    _ZSH_PROMPT_SANDBOX="%B%F{white}${IT}sbx${it}%f%b "
  fi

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
    echo "%F{208}aws:${AWS_VAULT}%f "
  fi
}

PROMPT='%(?. .%F{yellow}%B!%b)${_ZSH_PROMPT_SANDBOX}${_ZSH_PROMPT_SSH}$(_zsh_venv_prompt)${_ZSH_PROMPT_USER} ${_ZSH_PROMPTARROW} '
RPROMPT='$(_zsh_aws_vault_prompt)%F{240}${timer_show} %F{grey}%3~ ${vcs_info_msg_0_}%f'

alias :q='exit'
alias cdp='cd $(git rev-parse --show-toplevel 2> /dev/null || echo -n ".")'
alias cl='clear'
alias g='git'
alias py='python'
