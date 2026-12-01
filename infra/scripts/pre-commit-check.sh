#!/usr/bin/env bash
# Called by pre-commit with the changed files under infra/modules and
# infra/stacks. Runs validate, tflint and the Terraform tests for every folder
# a change can affect:
#   - the changed module or stack itself;
#   - every stack that calls a changed module;
#   - every stack when a shared file in stacks/_common changes.
set -euo pipefail

INFRA="$(cd "$(dirname "$0")/.." && pwd)"
cd "$INFRA"

all_stacks() { find stacks/zone stacks/env -mindepth 1 -maxdepth 1 -type d | sort; }

DIRS=()
add() { local d; for d in "${DIRS[@]:-}"; do [[ "$d" == "$1" ]] && return; done; DIRS+=("$1"); }

for file in "$@"; do
  rel="${file#infra/}"
  case "$rel" in
    stacks/_common/*)
      while IFS= read -r s; do add "$s"; done < <(all_stacks)
      ;;
    modules/*)
      module="$(cut -d/ -f1-2 <<<"$rel")"
      add "$module"
      while IFS= read -r s; do
        grep -qs "source *= *\"../../../$module\"" "$s"/*.tf && add "$s"
      done < <(all_stacks)
      ;;
    stacks/zone/* | stacks/env/*)
      add "$(cut -d/ -f1-3 <<<"$rel")"
      ;;
  esac
done

[[ ${#DIRS[@]} -gt 0 ]] || exit 0
FAILED=0
for d in "${DIRS[@]}"; do
  [[ -d "$d" ]] || continue
  scripts/check.sh validate "$d" || FAILED=1
  scripts/check.sh lint "$d" || FAILED=1
  scripts/check.sh test "$d" || FAILED=1
done
exit "$FAILED"
