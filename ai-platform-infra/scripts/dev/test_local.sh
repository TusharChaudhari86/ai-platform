#!/usr/bin/env bash
# Every check that runs on a laptop with no Azure access and no Docker:
#   1. Terraform fmt, generated roots, terraform test (mocked providers), validate,
#      pipeline and onboarding script tests  (scripts/ci/static_checks.sh)
#   2. M0 sign-in spike unit tests
#   3. Local harness: scenario tests and the real-HTTP smoke run
# Usage: scripts/dev/test_local.sh [--skip-terraform]
# Terraform needs network on first run to download providers.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
python_bin="${PYTHON_BIN:-python3.11}"
skip_terraform=false
[[ "${1:-}" == "--skip-terraform" ]] && skip_terraform=true

venv() {  # venv <dir> <requirements>: create, and reinstall when requirements change
  if [[ ! -x "$1/bin/python" ]]; then
    "$python_bin" -m venv "$1"
  fi
  if [[ ! -f "$1/.installed" || "$2" -nt "$1/.installed" ]]; then
    if command -v uv >/dev/null; then
      uv pip install -q --python "$1/bin/python" -r "$2"
    else
      "$1/bin/python" -m pip install -q -r "$2"
    fi
    touch "$1/.installed"
  fi
}

cd "$repo"
venv scripts/.venv scripts/requirements-dev.txt
venv spike/m0-signin/.venv spike/m0-signin/requirements.txt
venv local/.venv local/requirements.txt

if [[ "$skip_terraform" == false ]]; then
  echo "== 1/3 static checks"
  PYTHON=scripts/.venv/bin/python scripts/ci/static_checks.sh
else
  echo "== 1/3 static checks (Terraform skipped)"
  scripts/.venv/bin/python -m pytest -q scripts
fi

echo "== 2/3 M0 sign-in spike"
(cd spike/m0-signin && .venv/bin/python -m pytest -q)

echo "== 3/3 local harness"
(cd local && .venv/bin/python -m pytest && .venv/bin/python smoke.py)

echo "All local checks passed."
