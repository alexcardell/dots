usage() {
  printf 'Usage: agent inspect [%s]\n' "$(IFS='|'; echo "${harnesses[*]}")"
}
case "${1:-}" in
  --help|-h) usage; exit 0 ;;
  inspect) shift ;;
  *) usage >&2; exit 2 ;;
esac
if (( $# > 1 )); then usage >&2; exit 2; fi
selected=${1-${harnesses[0]}}
valid=false
for harness in "${harnesses[@]}"; do
  if [[ "$selected" == "$harness" ]]; then valid=true; break; fi
done
if [[ "$valid" == false ]]; then usage >&2; exit 2; fi

worktree=$(git rev-parse --show-toplevel)
worktree=$(realpath -- "$worktree")
common=$(git rev-parse --path-format=absolute --git-common-dir)
common=$(realpath -- "$common")
project=${common%/.git}
if [[ "$project" == "$common" || ( "$worktree" != "$project" && "$worktree" != "$project/"* ) ]]; then
  echo 'Expected a primary checkout with .git or a worktree nested under that checkout.' >&2
  exit 1
fi
digest=$(printf '%s' "$common" | sha256sum)
jq -n --arg vm "agent-${digest:0:24}" --arg project "$project" \
  --arg worktree "$worktree" --arg cwd "$(pwd -P)" --arg harness "$selected" \
  '{vm: $vm, project: $project, worktree: $worktree, cwd: $cwd, harness: $harness}'
