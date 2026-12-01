# Module: apim_kill_switch

The kill switch (plan D13): two APIM named values every platform policy checks first.

## What it guarantees

- `kill-switch-global`: `true` returns 503 to everyone.
- `kill-switch-blocklist`: comma-separated client IDs or MCP server names to refuse.
- Terraform creates them and then never changes their values; operators flip them.

Used by: `env/gateway`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/apim_kill_switch
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
