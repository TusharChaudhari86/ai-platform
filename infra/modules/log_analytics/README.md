# Module: log_analytics

A Log Analytics workspace.

## What it guarantees

- No workspace keys (Entra only); access by resource permissions.
- Public ingestion and query off unless turned on.
- Optional daily ingestion cap as a cost guard.

Used by: `zone/shared`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/log_analytics
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
