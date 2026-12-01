# Module: app_insights

A workspace-based Application Insights component.

## What it guarantees

- Entra-only ingestion, client IP masking.
- Retention limited to the values App Insights accepts (30 by default, not Azure's 90).
- Public ingestion and query off unless turned on.

Used by: `env/foundation`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/app_insights
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
