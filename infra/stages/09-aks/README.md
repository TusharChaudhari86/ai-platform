# Stage 9: AKS

Creates DEV's private AKS cluster for `mcp-gateway` (plan D3). Workloads are deployed by Helm and Argo CD, outside this repo; workload identity for `mcp-gateway` comes in stage 12.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Managed identity | `id-aiplat-dev-eus-aks` | `rg-aiplat-dev-eus` | Control plane. Network Contributor on the VNet, Managed Identity Operator on the kubelet identity |
| Managed identity | `id-aiplat-dev-eus-aks-kubelet` | `rg-aiplat-dev-eus` | Nodes. AcrPull on the registry |
| AKS cluster | `aks-aiplat-dev-eus` | `rg-aiplat-dev-eus` | Kubernetes 1.36, Free tier |
| System node pool | `system` | — | `snet-aks-system`; 1 × `Standard_D2als_v6` (2 vCPU, 4 GB), scales to 2; 30 GB OS disk |
| Node resource group | `rg-aiplat-dev-eus-aks-nodes` | — | Created and managed by AKS: node VMs, disks, load balancer, its public IP |
| Role assignment | — | — | You get Azure Kubernetes Service RBAC Cluster Admin |

## Cost

About USD 77 a month while running, billed while idle:

| Item | About |
|---|---|
| Control plane (Free tier) | USD 0 |
| 1 × Standard_D2als_v6 node | USD 50 |
| 30 GB OS disk | USD 5 |
| Standard load balancer and its public IP (outbound traffic) | USD 22 |

Stop the cluster when you are not using it; node VMs stop billing:

```bash
az aks stop  -g rg-aiplat-dev-eus -n aks-aiplat-dev-eus
az aks start -g rg-aiplat-dev-eus -n aks-aiplat-dev-eus
```

## Settings

- **Private API server**, no public FQDN. Entra sign-in with Azure RBAC; local accounts off.
- **No VPN in DEV:** `kubectl` runs through `az aks command invoke` (`run_command_enabled = true`). The code default is off, for production.
- Azure CNI Overlay with Cilium dataplane and network policy. Pods use `192.168.0.0/16`, services `172.16.0.0/16`; neither may overlap the VNet or anything peered later.
- Outbound through the cluster's load balancer (no hub firewall, stage 2).
- OIDC issuer and workload identity on.
- Azure Linux nodes, encryption at host, autoscaling, automatic patch upgrades and weekly node image updates, unused images cleaned every 48 hours.
- **DEV runs workloads on the single system node** (`user_node_pool = null`). The code default is a separate user pool.
- **Container Insights off in DEV:** container logs would use up the workspace's 100 MB daily cap within hours. The code default is on.

## Before you start

```bash
az provider register --namespace Microsoft.ContainerService
az provider register --namespace Microsoft.Compute
az feature register --namespace Microsoft.Compute --name EncryptionAtHost
# wait until all three show Registered (the feature can take 10 to 20 minutes)
az provider show -n Microsoft.ContainerService --query registrationState -o tsv
az provider show -n Microsoft.Compute --query registrationState -o tsv
az feature show --namespace Microsoft.Compute --name EncryptionAtHost --query properties.state -o tsv
# once more, to pick up the feature
az provider register --namespace Microsoft.Compute

# vCPU quota for the node size (needs at least 4 free: 2 for the node, 2 for upgrade surge)
az vm list-usage -l eastus -o json | jq -r '.[] | select(.name.value=="standardDalv6Family" or .name.value=="cores") | "\(.name.value) \(.currentValue)/\(.limit)"'
```

Values are in `../../env/dev/09-aks.tfvars`.

## Test without Azure

```bash
terraform init -backend=false
# 9 passed, mocked provider
terraform test
```

## Plan and inspect

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/09-aks.tfstate"
# must be dev/09-aks.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/09-aks.tfvars -out=tfplan
```

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_kubernetes_cluster") | .change.after | {name, kubernetes_version, sku_tier, private_cluster_enabled, local_account_disabled, run_command_enabled, workload_identity_enabled, network_profile, default_node_pool: [.default_node_pool[] | {vm_size, min_count, max_count, os_sku, os_disk_size_gb, host_encryption_enabled}]}'
```

Expect 7 to create: two identities, four role assignments, the cluster.

## Apply

```bash
# about 10 minutes
terraform apply tfplan
terraform output
```

## Check in Azure

```bash
RG=rg-aiplat-dev-eus
AKS=aks-aiplat-dev-eus

# Cluster settings
az aks show -g $RG -n $AKS --query "{version:currentKubernetesVersion, state:powerState.code, tier:sku.tier, private:apiServerAccessProfile.enablePrivateCluster, localAccounts:!disableLocalAccounts, azureRbac:aadProfile.enableAzureRbac, workloadIdentity:securityProfile.workloadIdentity.enabled, network:networkProfile.{plugin:networkPlugin, mode:networkPluginMode, dataplane:networkDataplane, outbound:outboundType}}" -o jsonc

# Node pool
az aks nodepool list -g $RG --cluster-name $AKS --query "[].{name:name, size:vmSize, count:count, min:minCount, max:maxCount, os:osSku, hostEncryption:enableEncryptionAtHost}" -o table

# kubectl through run command (your role can take a few minutes to apply)
az aks command invoke -g $RG -n $AKS --command "kubectl get nodes -o wide"
az aks command invoke -g $RG -n $AKS --command "kubectl get pods -A"

# Nodes can pull from the registry (pulls the test image if you pushed one in stage 4)
az aks check-acr -g $RG -n $AKS --acr acraiplatnonprodtdc.azurecr.io
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `MissingSubscriptionRegistration` | Run the provider registrations above |
| `EncryptionAtHost` not enabled for the subscription | Feature not registered yet, or Microsoft.Compute not re-registered after it |
| `ErrCode_InsufficientVCPUQuota` | No vCPU quota for the node's VM family. `Standard_B2als_v2` (about half the price) needs `standardBasv2Family` quota; this subscription has 0 and Azure refuses automatic increases in East US (`QuotaNotAvailableForResource`), so only a support request can raise it. DEV therefore uses `Standard_D2als_v6` |
| `VMSizeNotSupported` or `SkuNotAvailable` | Size not offered in East US; list sizes with `az vm list-skus -l eastus --resource-type virtualMachines -o table` |
| Kubernetes version not supported | Pick one from `az aks get-versions -l eastus -o table` |
| `Forbidden` from `kubectl` | Cluster Admin role not effective yet; wait a few minutes |
| `az aks check-acr` fails | It needs `kubectl` access to the private API server; run the same check later from inside the VNet, or confirm the AcrPull role with `az role assignment list --assignee <kubelet principal_id>` |

## Reused for production

Production runs this folder with `env/prod/09-aks.tfvars`: Standard tier, a system pool of 2 or more general-purpose nodes, a separate user pool, Container Insights on, run command off with access through a VPN or jump host, and `userDefinedRouting` through the hub firewall.
