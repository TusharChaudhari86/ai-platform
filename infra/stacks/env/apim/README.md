# Stack: apim (environment)

The environment's API Management instance: the single entry point for LLM and MCP traffic (plan D4). APIs and policies live in the `gateway` stack. It has its own state because it takes about 45 minutes to create and its management endpoint is sometimes briefly unavailable.

| Resource | Name in DEV | Notes |
|---|---|---|
| Public IP | `pip-aiplat-apim-dev-eus` | Standard, static; APIM in a VNet needs its own |
| API Management | `apim-aiplat-dev-eus` | Developer tier in `snet-apim`, External mode. Gateway: `https://apim-aiplat-dev-eus.azure-api.net` |
| Managed identity | `id-aiplat-apim-dev-eus` | User-assigned, on APIM; the platform API trusts it to sign token exchanges for mcp-gateway (federated credential in `gateway`) |
| Diagnostic setting | `diag-aiplat-nonprod-eus` | Gateway logs to the zone workspace |
| Alert | `alert-aiplat-apim5xx-dev-eus` | More than 5 server errors in 5 minutes. Off in DEV (`alerts_enabled = false`) |

Cost: Developer is about USD 50 a month plus about USD 4 for the IP, billed while idle. It is the cheapest tier that can sit in a VNet, which APIM needs to reach Azure OpenAI's and Event Hubs' firewalls and AKS. No SLA. Code defaults are Premium and Internal mode, for production.

Needs: `foundation` (subnet and NSG rules), `shared`. Provider registered: `Microsoft.ApiManagement`.

Values: `environments/<env>/apim.tfvars`.

## Deploy

```bash
# from infra/
./tf dev apim test
./tf dev apim plan
./tf dev apim apply
./tf dev apim output
```

`plan` saves the plan; `apply` applies only that saved plan.

Let the apply finish; do not interrupt it.

## Checks

```bash
az apim show -g rg-aiplat-dev-eus --name apim-aiplat-dev-eus --query "{sku:sku.name, state:provisioningState, vnetType:virtualNetworkType, identity:identity.type, uami:keys(identity.userAssignedIdentities)}" -o jsonc
curl -s -o /dev/null -w '%{http_code}\n' https://apim-aiplat-dev-eus.azure-api.net/status-0123456789abcdef
```

The second command prints 200.

| Symptom | Cause |
|---|---|
| `ManagementApiRequestFailed ... :3443` on plan | Developer tier's management endpoint briefly unavailable; retry in a few minutes |
| Name taken after a destroy | Soft-deleted for 48 hours; this stack purges on destroy, or `az apim deletedservice purge --service-name apim-aiplat-dev-eus --location eastus` |
