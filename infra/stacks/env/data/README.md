# Stack: data (environment)

The environment's data services, with diagnostics and alerts for them.

| Resource | Name in DEV | Notes |
|---|---|---|
| Key Vault | `kv-aiplat-dev-eus` | Standard, Azure RBAC only. Admits the AKS subnets and, in DEV, `operator_ips` |
| Event Hubs namespace | `evhns-aiplat-dev-eus` | Standard, 1 throughput unit (about USD 22 a month). No SAS keys. Admits the AKS and APIM subnets and, in DEV, `operator_ips` (read only: Data Receiver for `operator_object_ids`) |
| Event hubs | `evh-mcp-exchanges`, `evh-llm-requests` | One per path. Carry capture events and the log events of the logging plan (APIM edge events, gateway call events, access changes), told apart by CloudEvents `type`. 7 days in DEV (free on Standard) |
| Consumer group | `log-ingest` on both hubs | log-ingest's own position; the operators' reader keeps `$Default` |
| Storage account | `staiplatevdeveus` | Evidence. No keys, no IP allowed; trusted services and the AKS subnets only |
| Containers | `outbox`, `evidence`, `log-checkpoints`, `log-quarantine` | `evidence` is immutable (1 day, unlocked in DEV; 365 days, locked by default); in DEV evidence blobs are deleted 1 day after creation (`evidence_delete_after_days`) |
| Data collection rule | `dcr-aiplat-logs-dev-eus` | Direct kind: log-ingest posts rows to its own endpoint, which writes them into the zone workspace's `Aiplat*_CL` tables (see output `log_ingestion`) |
| Azure OpenAI | `oai-aiplat-dev-eus` | No API keys. Admits the APIM subnet, the AKS subnets (mcp-gateway, plan D26) and, in DEV, `operator_ips` |
| Model deployment | `gpt-5-mini` | GlobalStandard, 1,000 tokens per minute; pay per token |
| Alerts | `alert-aiplat-<what>-dev-eus` | Azure OpenAI throttling, Event Hubs throttling, Event Hubs server errors. Off in DEV (`alerts_enabled = false`) |

DEV-only choices in `environments/dev/data.tfvars`:
- `operator_access_enabled = true`: operators may add secrets, call the model and read the audit hubs from their IPs. Off by default.
- `capture_enabled = false`: Event Hubs Capture costs about USD 73 a month. On by default.
- Purge protection off and 7-day recovery on Key Vault, so a destroy frees the name.

Needs: `foundation` (subnets with service endpoints), `shared` (workspace, action group). Providers registered: `Microsoft.KeyVault`, `Microsoft.EventHub`, `Microsoft.CognitiveServices`.

## Deploy

```bash
# from infra/
./tf dev data test
./tf dev data plan
./tf dev data apply
./tf dev data output
```

`plan` saves the plan; `apply` applies only that saved plan.

## Checks

```bash
az keyvault show -n kv-aiplat-dev-eus --query "{rbac:properties.enableRbacAuthorization, defaultAction:properties.networkAcls.defaultAction, ips:properties.networkAcls.ipRules[].value, subnets:length(properties.networkAcls.virtualNetworkRules)}" -o jsonc
az eventhubs eventhub list -g rg-aiplat-dev-eus --namespace-name evhns-aiplat-dev-eus --query "[].name" -o tsv
az storage container-rm list -g rg-aiplat-dev-eus --storage-account staiplatevdeveus --query "[].{name:name, immutable:hasImmutabilityPolicy}" -o table
az cognitiveservices account deployment list -g rg-aiplat-dev-eus -n oai-aiplat-dev-eus --query "[].{name:name, sku:sku.name, capacity:sku.capacity}" -o table
```

`az storage blob list` against the evidence account from a laptop fails with `AuthorizationFailure`; that is expected.

| Symptom | Cause |
|---|---|
| `InsufficientQuota` on the model | No quota for that model and deployment type; `az cognitiveservices usage list -l eastus -o table` shows what you have |
| Subnet rule rejected | `foundation` not applied, or the subnet lacks the service endpoint |
