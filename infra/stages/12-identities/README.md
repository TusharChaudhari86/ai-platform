# Stage 12: identities and rights

Grants each component exactly the access it needs, and makes the evidence container immutable.

| Identity | Gets | On |
|---|---|---|
| `id-aiplat-dev-eus-mcp-gateway` (client ID `00000000-5c4b-4000-8000-000000000005`) | Key Vault Secrets User | `kv-aiplat-dev-eus-tdc` |
| same | Azure Event Hubs Data Sender | `mcp-exchanges` hub only |
| same | Storage Blob Data Contributor | `outbox` container only |
| same | Monitoring Metrics Publisher | `appi-aiplat-dev-eus` |
| APIM managed identity | Cognitive Services OpenAI User | `oai-aiplat-dev-eus-tdc` |
| same | Azure Event Hubs Data Sender | `llm-requests` hub only |

Also:

- **Workload identity:** a federated credential lets pods running as service account `mcp-gateway` in namespace `mcp-gateway` on `aks-aiplat-dev-eus` get tokens for the mcp-gateway identity, with no secret. The service account needs the annotation `azure.workload.identity/client-id: 00000000-5c4b-4000-8000-000000000005` and pods the label `azure.workload.identity/use: "true"`.
- **Immutability:** blobs in `evidence` cannot be changed or deleted for `evidence_retention_days`. DEV: 1 day, unlocked (can be removed). Production default: 365 days, locked (can never be shortened).
- The Event Hubs namespace's own right to write Capture files lives in stage 6, next to Capture.

Storage IDs are built from names rather than read, because reading the evidence account would call its data endpoint, which admits no laptop IP.

## Test without Azure

```bash
terraform init -backend=false
# 6 passed, mocked provider
terraform test
```

## Plan and apply

AKS must be running (the plan reads its OIDC issuer).

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/12-identities.tfstate"
# must be dev/12-identities.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/12-identities.tfvars -out=tfplan
terraform apply tfplan
terraform output
```

Expect 9 to create.

## Check in Azure

```bash
# mcp-gateway rights
az role assignment list --all --assignee $(az identity show -g rg-aiplat-dev-eus --name id-aiplat-dev-eus-mcp-gateway --query principalId -o tsv) \
  --query "[].{role:roleDefinitionName, on:scope}" -o table

# APIM rights
az role assignment list --all --assignee $(az apim show -g rg-aiplat-nonprod-shared-eus --name apim-aiplat-nonprod-eus-tdc --query identity.principalId -o tsv) \
  --query "[].{role:roleDefinitionName, on:scope}" -o table

# Federated credential
az identity federated-credential list -g rg-aiplat-dev-eus --identity-name id-aiplat-dev-eus-mcp-gateway --query "[].{subject:subject, issuer:issuer}" -o jsonc

# Immutability
az storage container-rm show -g rg-aiplat-dev-eus --storage-account staiplatdevevtdc --name evidence --query "{immutable:hasImmutabilityPolicy, policy:immutabilityPolicy.{days:immutabilityPeriodSinceCreationInDays, state:state}}" -o jsonc
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| Reading `azurerm_kubernetes_cluster` fails | AKS is stopped; `az aks start` first |
| `PrincipalNotFound` on a role assignment | The new identity has not reached Entra yet; plan and apply again after a minute |
| Cannot remove the immutability policy | It is locked; locked policies can only be extended |

## Reused for production

Production runs this folder with `env/prod/12-identities.tfvars`: same namespace and service account as the production Helm release, 365 days (or longer), locked.
