# Stage 8: API Management

Creates the zone's APIM instance, the single entry point for LLM and MCP traffic (plan D4). No APIs yet: the LLM API comes in stage 13, the MCP API in stage 14.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Public IP | `pip-aiplat-nonprod-eus-apim` | `rg-aiplat-nonprod-shared-eus` | Standard, static; APIM in a VNet needs its own |
| API Management | `apim-aiplat-nonprod-eus-tdc` | `rg-aiplat-nonprod-shared-eus` | Developer tier, in `snet-apim` (10.20.3.0/24), External mode |

Gateway: `https://apim-aiplat-nonprod-eus-tdc.azure-api.net`

## Cost and tier

Developer is about USD 50 a month plus about USD 4 for the public IP, billed while idle. It is the cheapest tier that can be placed in a VNet, which APIM needs to reach the private Azure OpenAI endpoint (stage 10) and `mcp-gateway` on AKS (stage 14). Consumption and Basic v2 are cheaper but cannot reach private backends. Developer has no SLA.

## Settings

- **External** mode: the gateway answers on the internet (your laptop can call it); calls to backends go through the VNet. The code defaults to Internal, gateway reachable only from the VNet, for production.
- System-assigned managed identity, used for Azure OpenAI and Event Hubs (rights in stage 12).
- Management API versions older than 2021-08-01 rejected.
- No TLS 1.0/1.1, SSL 3.0 or 3DES, towards clients or backends.
- Developer portal sign-up off.
- The APIM subnet's NSG (stage 2) admits only client HTTPS (443), APIM management (3443 from the `ApiManagement` service tag) and the load balancer probe (6390).

## Before you start

Stage 2 must be re-applied first: it now creates `snet-apim` and its NSG rules.

```bash
cd ../02-network && terraform apply tfplan && cd ../08-apim

az provider register --namespace Microsoft.ApiManagement
az provider show -n Microsoft.ApiManagement --query registrationState -o tsv   # wait for: Registered
```

Values are in `../../env/dev/08-apim.tfvars`. `publisher_email` receives APIM system notices; replace the placeholder with a mailbox you read if you want them.

## Test without Azure

```bash
terraform init -backend=false
terraform test            # 6 passed, mocked provider
```

## Plan and inspect

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/08-apim.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/08-apim.tfvars -out=tfplan
```

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_api_management") | .change.after | {name, sku_name, virtual_network_type, virtual_network_configuration, min_api_version, security, identity}'
```

Expect 2 to create: the public IP and APIM.

## Apply

```bash
terraform apply tfplan     # 30 to 60 minutes; let it finish
terraform output
```

Do not stop the apply. If the terminal closes, check the portal: APIM keeps deploying, and the next plan can import or retry.

## Check in Azure

```bash
RG=rg-aiplat-nonprod-shared-eus
APIM=apim-aiplat-nonprod-eus-tdc

# Tier, network mode, subnet, identity
az apim show -g $RG -n $APIM --query "{sku:sku.name, state:provisioningState, vnetType:virtualNetworkType, subnet:virtualNetworkConfiguration.subnetResourceId, gateway:gatewayUrl, identity:identity.type, minApi:apiVersionConstraint.minApiVersion}" -o jsonc

# Network status: every dependency should report success
az rest --method get --url "https://management.azure.com$(az apim show -g $RG -n $APIM --query id -o tsv)/networkstatus?api-version=2024-05-01" --query "[].networkStatus.connectivityStatus[].{name:name, status:status}" -o table

# Gateway health endpoint: expect 200
curl -s -o /dev/null -w "%{http_code}\n" https://$APIM.azure-api.net/status-0123456789abcdef
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `data.azurerm_subnet.apim` not found | Stage 2 not re-applied yet |
| `MissingSubscriptionRegistration` | Run the `az provider register` line above |
| Apply fails after a long time with a network error | NSG on `snet-apim` missing a rule; compare with stage 2 and check `networkstatus` |
| Name already taken | APIM names are global; change `unique_suffix` |
| Name taken after a destroy | Deleted APIM instances are soft-deleted for 48 hours; purge with `az apim deletedservice purge --service-name apim-aiplat-nonprod-eus-tdc --location eastus` |

## Reused for production

Production runs this folder with `env/prod/08-apim.tfvars`: Premium, Internal mode, its own subnet and public IP in the production VNet.
