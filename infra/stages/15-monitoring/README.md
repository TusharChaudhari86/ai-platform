# Stage 15: monitoring

Sends each resource's audit logs to the zone workspace (stage 3), raises alerts on the failures that need a person, and warns before the subscription overspends.

## Logs

| Resource | DEV categories | Code default |
|---|---|---|
| Key Vault | `AuditEvent` | same |
| APIM | `GatewayLogs` | same |
| Azure OpenAI | `Audit` | `Audit`, `RequestResponse` |
| Event Hubs | `OperationalLogs` | same |
| AKS | none | `kube-audit-admin`, `guard` |
| Registry | `ContainerRegistryLoginEvents` | plus `ContainerRegistryRepositoryEvents` |
| State storage (blobs) | `StorageWrite`, `StorageDelete` | same |
| Evidence storage (blobs) | `StorageWrite`, `StorageDelete` | same |

DEV keeps to low-volume categories because the workspace stops ingesting at 100 MB a day (stage 3). AKS control-plane logs alone can exceed that. No metrics are exported; alerts read metrics directly.

## Alerts

All go to action group `ag-aiplat-dev-platform-api`, which mails your Azure sign-in address. Each alert costs about USD 0.10 a month.

| Alert | Fires when |
|---|---|
| `apim-5xx` | APIM returns more than 5 server errors in 5 minutes |
| `openai-throttled` | Azure OpenAI throttles more than 5 requests in 5 minutes |
| `event-hubs-throttled` | Event Hubs throttles any audit write |
| `event-hubs-server-errors` | Event Hubs returns any server error |
| `aks-node-not-ready` | A node is NotReady for 15 minutes (no data, so no alert, while the cluster is stopped) |

## Budget

`budget-aiplat-dev-platform-api` on the whole subscription: USD 150 a month, mails at 80% and 100% of actual cost and when the forecast passes 100%. Budgets are free.

## Test without Azure

```bash
terraform init -backend=false
# 6 passed, mocked provider
terraform test
```

## Plan and apply

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/15-monitoring.tfstate"
# must be dev/15-monitoring.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/15-monitoring.tfvars -out=tfplan
terraform apply tfplan
```

Expect 14 to create in DEV (7 diagnostic settings, action group, 5 alerts, budget).

## Check in Azure

```bash
# Diagnostic settings, per resource
terraform output diagnostics

# Alerts
az monitor metrics alert list -g rg-aiplat-dev-eus --query "[].{name:name, enabled:enabled, severity:severity}" -o table

# Budget
az consumption budget show --budget-name budget-aiplat-dev-platform-api --query "{amount:amount, spent:currentSpend.amount, forecast:forecastSpend.amount}" -o jsonc

# Logs arriving (a few minutes after any activity; call the LLM API from stage 13 first)
WS=$(az monitor log-analytics workspace show -g rg-aiplat-nonprod-shared-eus --workspace-name log-aiplat-nonprod-eus --query customerId -o tsv)
az monitor log-analytics query -w $WS --analytics-query "AzureDiagnostics | summarize count() by ResourceProvider, Category | order by count_ desc" -o table
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `Category ... is not supported` | That resource does not offer the category; list them with `az monitor diagnostic-settings categories list --resource <id>` |
| Budget start date rejected | `budget_start_date` must be the first of the current or a later month |
| No logs | Ingestion takes up to 15 minutes; or the 100 MB daily cap was reached (stage 3) |

## Reused for production

Production runs this folder with `env/prod/15-monitoring.tfvars`: the code-default categories (AKS audit included), a team mailbox, and a budget per environment.
