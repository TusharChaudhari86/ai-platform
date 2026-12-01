# Stage 6: audit pipeline

Creates where audit events go (plan D7): Event Hubs for the stream, and a storage account for the outbox and long-term evidence. Nothing sends yet. Capture into storage and immutability come in stage 12. Senders reach Event Hubs from the AKS and APIM subnets through their service endpoints (stage 2).

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Event Hubs namespace | `evhns-aiplat-dev-eus-tdc` | `rg-aiplat-dev-eus` | Standard, 1 throughput unit |
| Event hub | `mcp-exchanges` | — | Every MCP request and response from `mcp-gateway`. 2 partitions, 1-day retention in DEV |
| Event hub | `llm-requests` | — | APIM logger for the LLM path. Same settings |
| Storage account | `staiplatdevevtdc` | `rg-aiplat-dev-eus` | LRS in DEV |
| Container | `outbox` | — | Events `mcp-gateway` could not send yet, replayed in write order |
| Container | `evidence` | — | Capture target, made immutable in stage 12 |

## Cost

Event Hubs Standard with 1 throughput unit is about USD 22 a month whether used or not. It is the cheapest tier that has Capture; Basic does not, so the code rejects it. The storage account costs only what it stores.

## Settings

- Event Hubs: no SAS keys or connection strings, TLS 1.2. Firewall admits only `event_hubs_allowed_subnets` (AKS and APIM in DEV); with none, public access is off. System-assigned identity for Capture.
- Storage: no account keys or SAS, no anonymous access, TLS 1.2. No IP is allowed; only trusted Azure services (Event Hubs Capture) and `evidence_allowed_subnets` (AKS in DEV, for the outbox) pass the firewall. Deleted blobs and containers recoverable for 7 days.
- **Capture** (`capture_enabled`) copies every event into `evidence`, one folder per hub, written with the namespace's own identity, which holds Storage Blob Data Contributor on that container. On by default; **off in DEV** because it costs about USD 0.10 an hour (USD 73 a month). Turn it on while testing the evidence path, then off.
- Code defaults are production-grade (7-day hub retention, ZRS, Capture on); DEV tfvars set the cheapest values.

## Before you start

```bash
az provider register --namespace Microsoft.EventHub
# wait for: Registered
az provider show -n Microsoft.EventHub --query registrationState -o tsv
```

Values are in `../../env/dev/06-audit.tfvars`.

## Test without Azure

```bash
terraform init -backend=false
# 11 passed, mocked provider
terraform test
```

## Plan and inspect

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/06-audit.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/06-audit.tfvars -out=tfplan
```

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_eventhub_namespace") | .change.after | {name, sku, capacity, local_authentication_enabled, public_network_access_enabled, minimum_tls_version}'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_storage_account") | .change.after | {name, account_replication_type, shared_access_key_enabled, public_network_access, network_rules}'
```

Expect 6 to create: the namespace, two hubs, the storage account, two containers.

## Apply

```bash
terraform apply tfplan
terraform output
```

## Check in Azure

```bash
RG=rg-aiplat-dev-eus
NS=evhns-aiplat-dev-eus-tdc
SA=staiplatdevevtdc

# Event Hubs namespace
az eventhubs namespace show -g $RG -n $NS --query "{sku:sku.name, capacity:sku.capacity, localAuthDisabled:disableLocalAuth, public:publicNetworkAccess, tls:minimumTlsVersion, identity:identity.type}" -o jsonc

# Hubs
az eventhubs eventhub list -g $RG --namespace-name $NS --query "[].{name:name, partitions:partitionCount, retentionHours:retentionDescription.retentionTimeInHours}" -o table

# Evidence storage
az storage account show -g $RG -n $SA --query "{sku:sku.name, sharedKey:allowSharedKeyAccess, public:publicNetworkAccess, defaultAction:networkRuleSet.defaultAction, bypass:networkRuleSet.bypass, ips:networkRuleSet.ipRules}" -o jsonc

# Containers (read through the management API; the data endpoint is closed to your laptop)
az storage container-rm list -g $RG --storage-account $SA --query "[].name" -o tsv
```

`az storage blob list` against this account from the laptop fails with `AuthorizationFailure`. That is expected: no IP is allowed.

## If something goes wrong

| Symptom | Cause |
|---|---|
| `MissingSubscriptionRegistration` | Run the `az provider register` line above |
| Name already in use | Event Hubs and storage names are global; change `unique_suffix` |
| `AuthorizationFailure` on blob commands | Expected; the account admits no IP |

## Reused for production

Production runs this folder with `env/prod/06-audit.tfvars`: Premium (plan D11), more capacity, 7-day retention, ZRS or GZRS evidence storage.
