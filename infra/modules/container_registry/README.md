# Module: container_registry

A container registry.

## What it guarantees

- No admin user, no anonymous pull.
- Premium: public access denied except listed IPs (none means off), 7-day untagged retention, zone redundant.
- Standard: always public; IP rules are rejected so nobody assumes it is restricted.
- `AcrPush` for the listed principals.

Used by: `zone/shared`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/container_registry
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
