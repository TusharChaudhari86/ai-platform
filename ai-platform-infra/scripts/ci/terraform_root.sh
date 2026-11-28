#!/usr/bin/env bash
# Per-root Terraform workflow used by the Jenkinsfile (plan §8).
#
#   terraform_root.sh plan  <root> <key>   speculative or plan-of-record plan + plan checks
#   terraform_root.sh apply <root> <key>   apply the saved plan, then require a clean re-plan
#
# <root> is a path under environments/, for example dev/core; <key> is eastus,
# westus or global. Authentication comes from the agent's managed identity:
# ARM_USE_MSI=true and ARM_CLIENT_ID select which identity, set by the caller.
# Extra -var arguments for plan can be passed in TF_PLAN_EXTRA_ARGS.
set -euo pipefail

action="${1:?action: plan or apply}"
root="${2:?root, for example dev/core}"
key="${3:?key: eastus, westus or global}"

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
dir="$repo/environments/$root"
stack="$(basename "$root")"
python="${PYTHON:-python3}"

[[ -d "$dir" ]] || { echo "unknown root: $root" >&2; exit 2; }
[[ -f "$dir/backends/$key.hcl" ]] || { echo "no backend for $root/$key" >&2; exit 2; }
[[ "$root" != bootstrap* ]] || { echo "bootstrap is applied by the admin group, never by the pipeline" >&2; exit 2; }

init() {
  terraform -chdir="$dir" init -input=false -reconfigure -backend-config="backends/$key.hcl"
}

plan() {
  init
  local status=0
  # Plans never take the state lock; a saved plan fails on apply if state moved on.
  # shellcheck disable=SC2086
  terraform -chdir="$dir" plan -input=false -lock=false -detailed-exitcode \
    -var-file="inputs/$key.tfvars" ${TF_PLAN_EXTRA_ARGS:-} -out=tfplan || status=$?
  if [[ $status -eq 1 ]]; then
    exit 1
  fi
  terraform -chdir="$dir" show -json tfplan > "$dir/tfplan.json"
  "$python" "$repo/scripts/ci/plan_checks.py" "$dir/tfplan.json" --root-kind "$stack" \
    --json-report "$dir/plan-checks.json"
  if [[ "$stack" == "onboarding" ]]; then
    "$python" "$repo/scripts/ci/plan_checks.py" "$dir/tfplan.json" --root-kind onboarding \
      --classify-onboarding > "$dir/onboarding-class.txt"
    echo "onboarding classification: $(cat "$dir/onboarding-class.txt")"
  fi
  echo "plan exit code: $status (0 no changes, 2 changes)"
  echo "$status" > "$dir/plan-exit-code.txt"
}

apply() {
  [[ -f "$dir/tfplan" ]] || { echo "no saved plan; run plan first" >&2; exit 2; }
  init
  terraform -chdir="$dir" apply -input=false -lock-timeout=5m tfplan
  # The follow-up plan must be empty (plan §8 step 3).
  local status=0
  # shellcheck disable=SC2086
  terraform -chdir="$dir" plan -input=false -lock=false -detailed-exitcode \
    -var-file="inputs/$key.tfvars" ${TF_PLAN_EXTRA_ARGS:-} >/dev/null || status=$?
  if [[ $status -ne 0 ]]; then
    echo "follow-up plan is not clean (exit $status); investigate before the next change" >&2
    exit 1
  fi
}

case "$action" in
  plan) plan ;;
  apply) apply ;;
  *) echo "action must be plan or apply" >&2; exit 2 ;;
esac
