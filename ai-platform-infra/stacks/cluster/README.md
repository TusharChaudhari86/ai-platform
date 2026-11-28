# cluster stack

One private ARO cluster per zone and region (plan D3, D5, §9.3), applied by `environments/<zone>/cluster`.

- Cluster from `modules/aro_cluster`, on the landing spoke's subnets and route table, found by name.
- For each hosted environment (`dev` and `uat` on nonprod, `prod` on prod), two workload identities in that environment's core resource group, federated to namespace `aiplat-<env>`:

| Workload | Service account | Access |
|---|---|---|
| MCP gateway | `mcp-gateway` | Key Vault Secrets User; Event Hubs Data Sender on `mcp-exchanges`; Blob Data Contributor on `outbox` and `evidence` |
| First-party ingest | `first-party-ingest` | Key Vault Secrets User; Event Hubs Data Sender on `first-party` |

Apply after `core` for every hosted environment. `workload_client_ids` gives the client IDs GitOps puts on the service accounts. The UAT worker pool, namespaces and egress IPs are cluster manifests owned by GitOps.

Adding an environment to a zone means adding it to `environments` and applying its `core` first.
