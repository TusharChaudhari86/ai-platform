# Stack: aks (environment)

The environment's private AKS cluster (plan D3) and the workload identity of `mcp-gateway`, which is bound to this cluster.

| Resource | Name in DEV | Notes |
|---|---|---|
| Managed identities | `id-aiplat-aks-dev-eus`, `id-aiplat-akskubelet-dev-eus` | Control plane (Network Contributor on the VNet) and nodes (AcrPull on the zone registry, when `container_registry_enabled`; DEV has none and pulls from GitHub Container Registry with an image pull secret) |
| AKS cluster | `aks-aiplat-dev-eus` | Kubernetes 1.36, Free tier, private API server, Entra and Azure RBAC only |
| Node pool | `system` | 1 × `Standard_D2als_v6` (2 vCPU, 4 GB), scales to 2, 30 GB disk; runs workloads too in DEV |
| Node resource group | `rg-aiplat-aksnodes-dev-eus` | Created and managed by AKS |
| Managed identity | `id-aiplat-mcpgateway-dev-eus` | Federated to service account `mcp-gateway` in namespace `mcp-gateway` (`mcp_gateway_identity_enabled`, on in DEV). Rights: Key Vault Secrets User, Event Hubs Data Sender on both audit hubs, Storage Blob Data Contributor on `outbox`, Cognitive Services OpenAI User (plan D26), Monitoring Metrics Publisher |
| Its rights | — | Key Vault Secrets User; Event Hubs Data Sender on `evh-mcp-exchanges` only; Storage Blob Data Contributor on `outbox` only; Monitoring Metrics Publisher on App Insights |
| Alert | `alert-aiplat-aksnodenotready-dev-eus` | A node NotReady for 15 minutes. Off in DEV (`alerts_enabled = false`) |

Cost: about USD 86 a month while running (node 59, disk 5, load balancer and IP 22). Stop it when idle:

```bash
az aks stop  -g rg-aiplat-dev-eus --name aks-aiplat-dev-eus
az aks start -g rg-aiplat-dev-eus --name aks-aiplat-dev-eus
```

The cluster must be running for `plan` and `apply` of this stack.

DEV-only choices in `environments/dev/aks.tfvars`: Free tier, one pool, `private_cluster_enabled = false` (no VPN, so the API server is public but admitted only from `operator_ips`; sign in with `az aks get-credentials` and `kubelogin convert-kubeconfig -l azurecli`), `run_command_enabled = true` (fallback through `az aks command invoke`), Container Insights and control-plane logs off (they would use up the 100 MB daily log cap).

Needs: `foundation`, `data` (the identity's rights point at its resources), `shared` (registry, when enabled). Registered: `Microsoft.ContainerService`, `Microsoft.Compute`, feature `EncryptionAtHost`. Quota: 4 vCPUs of `standardDALSv6Family` (available by default). The burstable `Standard_B2als_v2` (about USD 27) needs `standardBasv2Family` quota, 0 by default.

## Deploy

```bash
# from infra/
./tf dev aks test
./tf dev aks plan
./tf dev aks apply
./tf dev aks output
```

`plan` saves the plan; `apply` applies only that saved plan.

## Checks

```bash
az aks show -g rg-aiplat-dev-eus --name aks-aiplat-dev-eus --query "{version:currentKubernetesVersion, power:powerState.code, private:apiServerAccessProfile.enablePrivateCluster, azureRbac:aadProfile.enableAzureRbac}" -o jsonc
az aks command invoke -g rg-aiplat-dev-eus --name aks-aiplat-dev-eus --command "kubectl get nodes -o wide"
# only where mcp_gateway_identity_enabled = true
az identity federated-credential list -g rg-aiplat-dev-eus --identity-name id-aiplat-mcpgateway-dev-eus --query "[].subject" -o tsv
```

| Symptom | Cause |
|---|---|
| `ErrCode_InsufficientVCPUQuota` | No vCPU quota for the node's VM family |
| `PrincipalNotFound` on a role assignment | A new identity has not reached Entra yet; plan and apply again |
