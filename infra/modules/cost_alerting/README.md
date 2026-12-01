# Module: cost_alerting

Where alerts go, and a subscription budget.

## What it guarantees

- An action group mailing one address.
- A monthly budget with warnings at 80% and 100% of actual cost and 100% of forecast.

Used by: `zone/shared`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/cost_alerting
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
