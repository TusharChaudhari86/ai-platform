# cluster stack

One private AKS cluster per zone and region (plan D3, D5, §9.3), applied by `environments/<zone>/cluster`.

- Cluster from `modules/aks_cluster`, on the landing spoke's node subnets, with the control-plane identity the landing stack created and the zone's registry (primary region), all found by name.
- Before the first apply, the network team grants the control-plane identity **Private DNS Zone Contributor** on the central `privatelink.<region>.azmk8s.io` zone (`landing` output `aks_control_plane_identity`).
- For each hosted environment (`dev` and `uat` on nonprod, `prod` on prod), two workload identities in that environment's core resource group, federated to namespace `aiplat-<env>`:

| Workload | Service account | Access |
|---|---|---|
| MCP gateway | `mcp-gateway` | Key Vault Secrets User; Event Hubs Data Sender on `mcp-exchanges`; Blob Data Contributor on `outbox` and `evidence` |
| First-party ingest | `first-party-ingest` | Key Vault Secrets User; Event Hubs Data Sender on `first-party` |

Apply after `landing` and after `core` for every hosted environment. `workload_client_ids` gives the client IDs GitOps puts on the service accounts. Namespaces, network policies, the ingress controller (internal load balancer with a fixed IP in `snet-aks-user`, which the APIM MCP backend resolves to) and a UAT node pool with its taint are cluster manifests owned by GitOps.

Adding an environment to a zone means adding it to `environments` and applying its `core` first.
