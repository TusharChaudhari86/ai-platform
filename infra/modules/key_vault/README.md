# Module: key_vault

A Key Vault for secrets. Terraform writes no secrets.

## What it guarantees

- Azure RBAC only, no access policies; not usable by VMs, disk encryption or ARM templates.
- Firewall denies everything except listed IPs and subnets; with neither, public access is off.
- Purge protection and 90-day recovery by default.
- `Key Vault Secrets Officer` for the listed principals.

Used by: `env/data`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/key_vault
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
