# Stage 3: observability

Creates the zone's Log Analytics workspace and DEV's Application Insights. Nothing sends data yet: diagnostic settings come in stage 15, App Insights is used once `mcp-gateway` runs.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Log Analytics workspace | `log-aiplat-nonprod-eus` | `rg-aiplat-nonprod-shared-eus` | Shared by DEV and later UAT. PerGB2018, 30-day retention, 100 MB (0.1 GB) daily cap in DEV, no workspace keys, access by resource |
| Application Insights | `appi-aiplat-dev-eus` | `rg-aiplat-dev-eus` | Per environment, data stored in the workspace. 30-day retention, Entra-only ingestion, IP masking on |

Both refuse key-based access. Public ingestion and query are off in the code; DEV turns them on in `../../env/dev/03-observability.tfvars` because there is no private link scope or VPN yet. Turn them off once one exists.

## Before you start

```bash
az provider register --namespace Microsoft.OperationalInsights
az provider register --namespace Microsoft.Insights
az provider show -n Microsoft.OperationalInsights --query registrationState -o tsv   # wait for: Registered
az provider show -n Microsoft.Insights --query registrationState -o tsv              # wait for: Registered
```

## Test without Azure

```bash
terraform init -backend=false
terraform test            # 7 passed, mocked provider
```

## Plan and inspect

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/03-observability.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/03-observability.tfvars -out=tfplan
```

`-reconfigure` is only needed if you ran the `-backend=false` test init in this folder first.

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | .change.after | {name, resource_group_name, local_authentication_enabled, internet_ingestion_access_type, internet_query_access_type, internet_ingestion_enabled, internet_query_enabled, daily_quota_gb, retention_in_days}'
```

Expect 2 to create: the workspace and App Insights.

## Apply

```bash
terraform apply tfplan
terraform output
```

## Check in Azure

```bash
# Workspace: retention, cap, key access off, public access
az monitor log-analytics workspace show -g rg-aiplat-nonprod-shared-eus -n log-aiplat-nonprod-eus \
  --query "{retention:retentionInDays, dailyCapGb:workspaceCapping.dailyQuotaGb, localAuthDisabled:features.disableLocalAuth, resourcePermissions:features.enableLogAccessUsingOnlyResourcePermissions, ingestion:publicNetworkAccessForIngestion, query:publicNetworkAccessForQuery}" -o jsonc

# App Insights: linked to the workspace, key access off
az resource show -g rg-aiplat-dev-eus -n appi-aiplat-dev-eus --resource-type Microsoft.Insights/components \
  --query "{workspace:properties.WorkspaceResourceId, localAuthDisabled:properties.DisableLocalAuth, ingestion:properties.publicNetworkAccessForIngestion, query:properties.publicNetworkAccessForQuery}" -o jsonc

# Query works with your Entra sign-in (empty result is fine)
az monitor log-analytics query -w "$(az monitor log-analytics workspace show -g rg-aiplat-nonprod-shared-eus -n log-aiplat-nonprod-eus --query customerId -o tsv)" \
  --analytics-query "Usage | take 5" -o table
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `MissingSubscriptionRegistration` | Run the `az provider register` lines above and wait for Registered |
| `ResourceGroupNotFound` | Stage 1 not applied, or different `common.tfvars` values |
| Workspace name already in use after a destroy | Deleted workspaces stay soft-deleted for 14 days; recover it in the portal, or delete it permanently with `az monitor log-analytics workspace delete` and its force option |
| Portal shows no data | Expected until stage 15 or `mcp-gateway` sends telemetry |

## Reused for production

Production runs this folder with `env/prod/03-observability.tfvars`: its own workspace `log-aiplat-prod-eus`, longer retention, no cap, and public ingestion and query off behind a private link scope.
