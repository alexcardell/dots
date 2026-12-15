# shellcheck shell=bash

usage() {
  local harness
  printf 'Usage: msbx shell [--file PATH]...\n'
  printf '       msbx show | stop\n'
  printf '       msbx mount [--file PATH]... [--rw] DIRECTORY\n'
  # The Nix package defines the platform-specific harness list.
  # shellcheck disable=SC2154
  printf '       msbx inspect [%s]\n' "$(IFS='|'; echo "${harnesses[*]}")"
  for harness in "${harnesses[@]}"; do
    case "$harness" in
      codex) printf '       msbx codex [--file PATH]... [--nix-build] [ARGS...]\n' ;;
      copilot|pi) printf '       msbx %s [--file PATH]... [ARGS...]\n' "$harness" ;;
    esac
  done
  printf '\n--conf is an alias for --file. Repeat to layer configurations.\n'
}
action=${1:-}
case "$action" in
  --help|-h) usage; exit 0 ;;
  inspect|shell|show|stop|mount) shift ;;
  codex|copilot|pi)
    if [[ " ${harnesses[*]} " != *" $action "* ]]; then usage >&2; exit 2; fi
    shift
    ;;
  *) usage >&2; exit 2 ;;
esac
if [[ "$action" == inspect ]]; then
  if (( $# > 1 )); then usage >&2; exit 2; fi
  selected=${1-${harnesses[0]}}
  valid=false
  for harness in "${harnesses[@]}"; do
    if [[ "$selected" == "$harness" ]]; then valid=true; break; fi
  done
  if [[ "$valid" == false ]]; then usage >&2; exit 2; fi
elif [[ "$action" == show || "$action" == stop ]] && (( $# )); then
  usage >&2
  exit 2
fi

cwd=$(pwd -P)
if worktree=$(git rev-parse --show-toplevel 2>/dev/null) && [[ -n "$worktree" ]]; then
  worktree=$(realpath -- "$worktree")
  common=$(git rev-parse --path-format=absolute --git-common-dir)
  common=$(realpath -- "$common")
  project=${common%/.git}
  if [[ "$project" == "$common" || ( "$worktree" != "$project" && "$worktree" != "$project/"* ) ]]; then
    echo 'Expected a primary checkout with .git or a worktree nested under that checkout.' >&2
    exit 1
  fi
  identity=$common
else
  project=$cwd
  worktree=$cwd
  identity=directory:$cwd
fi
digest=$(printf '%s' "$identity" | sha256sum)
vm=agent-${digest:0:24}
if [[ "$action" != inspect ]]; then
  if [[ "$project" == *:* || "$project" == /nix || "$project" == /nix/* ]]; then
    echo 'Project path must be outside /nix and cannot contain a colon.' >&2
    exit 1
  fi
  # The Nix package supplies the helper, configuration and pinned guest flake.
  # shellcheck disable=SC2154
  exec python3 "$sandbox_helper" "$action" "$vm" "$project" "$worktree" "$cwd" \
    "$sandbox_config" "$guest_flake" "$guest_system" "$@"
fi

jq -n --arg vm "$vm" --arg project "$project" \
  --arg worktree "$worktree" --arg cwd "$cwd" --arg harness "$selected" \
  '{vm: $vm, project: $project, worktree: $worktree, cwd: $cwd, harness: $harness}'
