# Stage 9: AKS

**Status:** planned. The code is written after stage 8 is applied and checked; names and settings below are the intended design and may change then.

Creates DEV's private AKS cluster for `mcp-gateway` (plan D3). Workloads are deployed by Helm and Argo CD, outside this repo.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| AKS cluster | `aks-aiplat-dev-eus` | `rg-aiplat-dev-eus` | Free tier |
| System node pool | `system` | — | `snet-aks-system`, 1 to 3 nodes |
| User node pool | `user` | — | `snet-aks-user`, 1 to 3 nodes |

## Settings

- Private API server; Entra sign-in with Azure RBAC; local accounts off.
- Azure CNI Overlay with Cilium. Outbound type from stage 2 (`loadBalancer` in DEV).
- OIDC issuer and workload identity on.
- Azure Linux nodes, host encryption, autoscaling.
- Kubelet identity gets AcrPull on the registry from stage 4.
- Container Insights to the workspace from stage 3.
- Kubernetes 1.32 or later, patch upgrades automatic.

## Depends on

Stages 2, 3 and 4. Providers `Microsoft.ContainerService` and `Microsoft.Compute` registered, and the `EncryptionAtHost` feature registered.

## Decide at this stage

| Input | Notes |
|---|---|
| Kubernetes version | 1.32 or later, supported in East US |
| Cluster admin group | Entra group object ID |
| Node size | Small general-purpose size in DEV |
| How you reach the private API server | No VPN in DEV: keep `az aks command invoke` enabled, or add a jump host. Without one of these, `kubectl` from the laptop cannot connect |
