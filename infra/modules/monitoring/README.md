# Module: monitoring

Diagnostic settings and metric alerts for the resources of one stack, so monitoring is owned with the resource.

## What it guarantees

- Only resources with a non-empty category list send logs.
- Alert names follow a format from `naming`; alerts require an action group.

Used by: `zone/shared`, `env/data`, `env/apim`, `env/aks`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/monitoring
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
