# aks_cluster

Private AKS cluster for one zone and region (plan D3, §9.3), with secretless workload identity.

| Setting | Value | Why |
|---|---|---|
| API server | Private, `privatelink.<region>.azmk8s.io` from the central DNS zone | No public endpoint; no duplicate DNS zone (§9.1). `System` only for a sandbox |
| Access | Entra with Azure RBAC; local accounts and run command disabled | No static kubeconfig to leak |
| Workload identity | OIDC issuer and workload identity enabled | `mcp-gateway` reaches Key Vault, Event Hubs and storage without secrets |
| Network | Azure CNI Overlay, Cilium data plane and network policy, outbound `userDefinedRouting` | Pods off the VNet range; policy enforced; all egress through the firewall |
| Pools | `system` (add-ons only) and `user` (platform workloads), three zones, autoscaled, minimum three each, Azure Linux, FIPS, host encryption | A zone or node loss leaves the gateway's three replicas schedulable |
| Control plane SLA | `Standard` tier (`Free` rejected) | Financially backed uptime |
| Upgrades | `patch` channel, `NodeImage` OS channel | Patches and node images without version jumps |
| Monitoring | Container insights with managed-identity auth, when a workspace is given | |

## Prerequisites (outside Terraform)

| What | Who | Source |
|---|---|---|
| `Microsoft.Compute/EncryptionAtHost` feature registered, then `Microsoft.Compute` re-registered; `Microsoft.ContainerService` registered in the cluster and hub subscriptions | Cloud team (`scripts/m0/inventory.sh` reports state) | [Host encryption](https://learn.microsoft.com/en-us/azure/aks/enable-host-encryption) |
| Private DNS Zone Contributor on the central `privatelink.<region>.azmk8s.io` zone for the control-plane identity; zone linked to the hub DNS VNet; conditional forwarder for that zone to 168.63.129.16; nodes reach DNS on UDP and TCP 53 | Network team | [Private clusters, hub and spoke with custom DNS](https://learn.microsoft.com/en-us/azure/aks/private-clusters#hub-and-spoke-with-custom-dns-for-private-aks-clusters) |
| Firewall allows: `mcr.microsoft.com`, `*.data.mcr.microsoft.com`, `mcr-0001.mcr-msedge.net`, `management.azure.com`, `login.microsoftonline.com`, `packages.microsoft.com`, `acs-mirror.azureedge.net`, `packages.aks.azure.com`, NTP (UDP 123); Azure Monitor (`AzureMonitor` service tag 443, `*.ods.opinsights.azure.com`, `*.oms.opinsights.azure.com`, `*.monitoring.azure.com`, `*.ingest.monitor.azure.com`, `global.handler.control.monitor.azure.com`, `<region>.handler.control.monitor.azure.com`, `dc.services.visualstudio.com`); Azure Policy (`data.policy.core.windows.net`, `store.policy.core.windows.net`) | Network team, before the route table goes live | [Outbound rules](https://learn.microsoft.com/en-us/azure/aks/outbound-rules-control-egress) |
| A path into the network for `kubectl` (jump host or the private agents): run command is disabled, so `az aks command invoke` is not a fallback | Platform | |

Kubernetes 1.32 or later is enforced: Azure Linux 3.0 (and FIPS on Azure Linux) needs it, and Azure Linux 2.0 images were removed on 2026-10-31.

## Identities

| Identity | Created in | Rights |
|---|---|---|
| Control plane | `landing` stack (passed in) | Network Contributor on the spoke VNet, for the DNS zone link, subnets and internal load balancer, and on the route table (landing); Private DNS Zone Contributor on the central zone (network team, before this apply); Managed Identity Operator on the kubelet identity (here) |
| Kubelet | Here, cluster resource group | AcrPull on the platform registry |

The control-plane identity is created one step earlier so the network team can grant DNS rights before the cluster exists; AKS checks them at creation.

## Not verified against Azure

Plan gate G2: a throwaway private cluster with the central DNS zone, UDR egress and FIPS pools, applied through the pipeline identities. Node counts belong to the autoscaler after creation (`ignore_changes`).
