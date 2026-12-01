# Module: aks

A private AKS cluster with its control-plane and kubelet identities.

## What it guarantees

- Private API server, Entra sign-in with Azure RBAC, no local accounts.
- Azure CNI Overlay with Cilium; OIDC issuer and workload identity on.
- Azure Linux nodes with encryption at host, autoscaling, automatic patch and node image upgrades.
- The identities get their network, operator and `AcrPull` rights before the cluster is created.
- `Azure Kubernetes Service RBAC Cluster Admin` for the listed principals.

Used by: `env/aks`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/aks
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
