#!/usr/bin/env bash
# Static checks, no Azure access: format, validate, lint, test, and the unit
# tests of the Python scripts (py, needs uv).
#
# Usage: scripts/check.sh <fmt|validate|lint|test|py|all> [dir ...]
#   dir is a module or stack folder relative to infra/, for example
#   modules/key_vault or stacks/env/data. Default: every module and stack.
set -euo pipefail

INFRA="$(cd "$(dirname "$0")/.." && pwd)"
CMD="${1:-all}"
shift || true

export TF_PLUGIN_CACHE_DIR="$INFRA/.tfdata/plugin-cache"
export TF_IN_AUTOMATION=1
mkdir -p "$TF_PLUGIN_CACHE_DIR"

all_dirs() {
  (cd "$INFRA" && find modules stacks -name '*.tf' -not -path '*/.terraform/*' -not -path 'stacks/_common/*' -exec dirname {} \; | sort -u)
}

DIRS=("$@")
if [[ ${#DIRS[@]} -eq 0 ]]; then
  while IFS= read -r d; do DIRS+=("$d"); done < <(all_dirs)
fi

# Each folder gets its own data dir under .tfdata/check, so checks never touch
# the data dirs ./tf uses for real states.
init_dir() {
  local dir="$1"
  export TF_DATA_DIR="$INFRA/.tfdata/check/$dir"
  mkdir -p "$TF_DATA_DIR"
  # Modules commit no lock file; give them the stacks' pinned versions.
  if [[ "$dir" == modules/* && ! -f "$INFRA/$dir/.terraform.lock.hcl" ]]; then
    cp "$INFRA/stacks/_common/terraform.lock.hcl" "$INFRA/$dir/.terraform.lock.hcl"
  fi
  (cd "$INFRA/$dir" && terraform init -backend=false -input=false -no-color >"$TF_DATA_DIR/init.log" 2>&1) \
    || { cat "$TF_DATA_DIR/init.log"; return 1; }
}

run_fmt() { (cd "$INFRA" && terraform fmt -check -recursive -diff modules stacks environments); }

run_validate() {
  local dir="$1"
  init_dir "$dir" && (cd "$INFRA/$dir" && terraform validate -no-color >/dev/null) && echo "validate ok: $dir"
}

run_lint() {
  local dir="$1"
  (cd "$INFRA/$dir" && tflint --config "$INFRA/../.tflint.hcl" --no-color) && echo "lint ok:     $dir"
}

run_test() {
  local dir="$1"
  [[ -d "$INFRA/$dir/tests" ]] || { echo "no tests:    $dir"; return 0; }
  init_dir "$dir" || return 1
  local out
  if out="$(cd "$INFRA/$dir" && terraform test -no-color 2>&1)"; then
    echo "test ok:     $dir ($(echo "$out" | tail -1 | sed 's/Success! //'))"
  else
    echo "$out"
    echo "test FAILED: $dir"
    return 1
  fi
}

# Python scripts' unit tests (no Azure, no Terraform); uv installs pytest.
run_py() {
  local out
  if out="$(cd "$INFRA" && uv run --quiet --with pytest --with azure-identity pytest -q stacks/env/identity/tests 2>&1)"; then
    echo "py ok:       $(echo "$out" | tail -1)"
  else
    echo "$out"
    echo "py FAILED"
    return 1
  fi
}

FAILED=0
case "$CMD" in
  fmt) run_fmt || FAILED=1 ;;
  py) run_py || FAILED=1 ;;
  validate | lint | test)
    for d in "${DIRS[@]}"; do "run_$CMD" "$d" || FAILED=1; done
    ;;
  all)
    run_fmt || FAILED=1
    run_py || FAILED=1
    for d in "${DIRS[@]}"; do
      run_validate "$d" || FAILED=1
      run_lint "$d" || FAILED=1
      run_test "$d" || FAILED=1
    done
    ;;
  *)
    echo "Usage: $0 <fmt|validate|lint|test|py|all> [dir ...]" >&2
    exit 2
    ;;
esac
exit "$FAILED"
