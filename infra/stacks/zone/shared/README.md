# Stack: shared (zone)

What the zone's environments really share: the log workspace, the container registry, and where alerts and budget warnings go.

| Resource | Name in nonprod | Notes |
|---|---|---|
| Log Analytics workspace | `log-aiplat-nonprod-eus` | 30-day retention, 100 MB daily cap, no workspace keys |
| Container registry | `craiplatnonprodeus` | Only when `container_registry_enabled` (default true; nonprod sets false to save about USD 20 a month: images live in GitHub Container Registry). Public, Entra sign-in only; operators get AcrPush |
| Action group | `ag-aiplat-nonprod-eus` | Mails `alert_email`; every stack's alerts notify it |
| Budget | `budget-aiplat-nonprod` | USD 150 a month on the subscription; warnings at 80% and 100% actual, 100% forecast |
| Diagnostic settings | `diag-aiplat-nonprod-eus` | Registry sign-ins, state account writes and deletes, and the subscription Activity Log (free to ingest), to the workspace |
| Log tables | `AiplatEdge_CL`, `AiplatGateway_CL`, `AiplatEvidence_CL`, `AiplatAccessChange_CL`, `AiplatPipeline_CL` | Written by log-ingest through each environment's data collection rule (logging plan) |
| KQL functions | `AiplatRequests()`, `AiplatTokenUsage()`, `AiplatAuthentication()`, `AiplatAuthorization()` and more | What dashboards query; see `modules/log_tables` |
| Workbook | "AI platform usage (nonprod)" | Free; tabs for usage, tokens, authentication, authorization, MCP, evidence, access changes, pipeline health |

Needs: `bootstrap`. Providers registered: `Microsoft.OperationalInsights`, `Microsoft.Insights`, `Microsoft.ContainerRegistry`.

Values: `environments/<zone>/shared.tfvars`. `model_prices` (real USD per million tokens) fills the cost columns; empty in nonprod. Production: Premium registry (private, `operator_ips` only), longer retention, no cap.

## Deploy

```bash
# from infra/
./tf nonprod shared test
./tf nonprod shared plan
./tf nonprod shared apply
./tf nonprod shared output
```

`plan` saves the plan; `apply` applies only that saved plan.

## Checks

```bash
az monitor log-analytics workspace show -g rg-aiplat-shared-nonprod-eus --workspace-name log-aiplat-nonprod-eus --query "{retention:retentionInDays, dailyCapGb:workspaceCapping.dailyQuotaGb, localAuthDisabled:features.disableLocalAuth}" -o jsonc
az acr show --name craiplatnonprodeus --query "{sku:sku.name, admin:adminUserEnabled, anonymousPull:anonymousPullEnabled}" -o jsonc
az consumption budget show --budget-name budget-aiplat-nonprod --query "{amount:amount, spent:currentSpend.amount}" -o jsonc
```

A destroyed workspace stays soft-deleted for 14 days; this stack deletes it permanently on destroy.
