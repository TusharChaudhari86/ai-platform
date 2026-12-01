# Module: workload_identity

A user-assigned identity federated to one Kubernetes service account, with a map of role assignments.

## What it guarantees

- Only the given service account on the given cluster's OIDC issuer can use the identity; no secret exists.
- Exactly the listed role assignments, each on its own scope.

Used by: `env/aks` (mcp-gateway).

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/workload_identity
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
