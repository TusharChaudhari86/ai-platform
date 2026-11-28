#!/usr/bin/env bash
# Merge request checks that need no Azure access (plan §8 step 1).
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
python="${PYTHON:-python3}"
cd "$repo"

terraform fmt -recursive -check -diff .
"$python" scripts/dev/generate_roots.py --check

for dir in modules/*/ stacks/*/ environments/bootstrap/; do
  echo "== terraform test $dir"
  terraform -chdir="$dir" init -backend=false -input=false >/dev/null
  terraform -chdir="$dir" test
done

for dir in environments/*/*/; do
  [[ "$dir" == environments/bootstrap/* ]] && continue
  echo "== terraform validate $dir"
  terraform -chdir="$dir" init -backend=false -input=false >/dev/null
  terraform -chdir="$dir" validate
done

"$python" -m pytest -q scripts
bash -n scripts/m0/inventory.sh scripts/ci/terraform_root.sh scripts/ci/static_checks.sh
