# Stage 7: models

Creates DEV's Azure OpenAI account and one model deployment. In normal use only APIM calls it (plan D1); APIM's rights come in stage 12, its route in stage 13.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Azure OpenAI account | `oai-aiplat-dev-eus-tdc` | `rg-aiplat-dev-eus` | S0; endpoint `https://oai-aiplat-dev-eus-tdc.openai.azure.com/` |
| Deployment | `gpt-5-mini` | — | Model `gpt-5-mini` version `2025-08-07`, GlobalStandard, capacity 1 (1,000 tokens per minute) |
| Role assignment | — | — | You get Cognitive Services OpenAI User: call models, not change them |

## Cost

Pay per token; nothing is billed while idle. `gpt-5-mini` is the cheapest chat model this subscription has quota for (`gpt-5.4-nano` has 0 quota), and GlobalStandard is the cheapest deployment type. GlobalStandard may process requests in any Azure region; use `DataZoneStandard` to keep them in the US.

## Settings

- No API keys: callers use Entra tokens.
- The account makes no outbound calls of its own.
- Firewall denies everything except `openai_allowed_ips` (your IP in DEV, for testing) and `openai_allowed_subnets` (APIM, through its Cognitive Services service endpoint from stage 2). With both empty, public access is off.
- The deployment stays on its version until Azure retires it (`2027-07-13` for this model).

## Before you start

```bash
az provider register --namespace Microsoft.CognitiveServices
# wait for: Registered
az provider show -n Microsoft.CognitiveServices --query registrationState -o tsv

# Quota for the model in East US (needs at least 1 free)
az cognitiveservices usage list -l eastus --query "[?name.value=='OpenAI.GlobalStandard.gpt-5-mini'].{name:name.value, used:currentValue, limit:limit}" -o table

# Other models available here
az cognitiveservices model list -l eastus --query "[?kind=='OpenAI' && model.capabilities.chatCompletion=='true'].{name:model.name, version:model.version}" -o table
```

Values are in `../../env/dev/07-models.tfvars`. Your IP is there and in `01-foundation.tfvars`; update both when it changes.

## Test without Azure

```bash
terraform init -backend=false
# 8 passed, mocked provider
terraform test
```

## Plan and inspect

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/07-models.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/07-models.tfvars -out=tfplan
```

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_cognitive_account") | .change.after | {name, kind, sku_name, local_auth_enabled, public_network_access_enabled, network_acls}'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_cognitive_deployment") | .change.after | {name, model, sku, version_upgrade_option}'
```

Expect 3 to create: the account, the deployment, your role.

## Apply

```bash
terraform apply tfplan
terraform output
```

## Check in Azure

```bash
RG=rg-aiplat-dev-eus
OAI=oai-aiplat-dev-eus-tdc

# Account settings
az cognitiveservices account show -g $RG -n $OAI --query "{endpoint:properties.endpoint, localAuthDisabled:properties.disableLocalAuth, public:properties.publicNetworkAccess, defaultAction:properties.networkAcls.defaultAction, allowedIps:properties.networkAcls.ipRules[].value}" -o jsonc

# Deployment
az cognitiveservices account deployment list -g $RG -n $OAI --query "[].{name:name, model:properties.model.name, version:properties.model.version, sku:sku.name, capacity:sku.capacity}" -o table

# Call the model with your Entra token (role can take a few minutes to apply)
TOKEN=$(az account get-access-token --resource https://cognitiveservices.azure.com --query accessToken -o tsv)
curl -s "https://$OAI.openai.azure.com/openai/v1/chat/completions" \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"model":"gpt-5-mini","messages":[{"role":"user","content":"Say hello in five words."}]}' | jq '.choices[0].message.content, .usage'
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `MissingSubscriptionRegistration` | Run the `az provider register` line above |
| `InsufficientQuota` | No quota for this model and deployment type. List what you have with `az cognitiveservices usage list -l eastus --query "[?limit > \`0\`]" -o table`, pick a model there, or request quota in the Azure AI Foundry portal |
| `DeploymentModelNotSupported` or unknown version | Model or version not offered in East US; check the model list |
| `401` or `PermissionDenied` on the test call | Role not effective yet; wait a few minutes |
| `403` with `Traffic is not from an approved private endpoint` or similar | Your IP changed; update `07-models.tfvars` and re-apply |
| Name or subdomain taken | The subdomain is global; change `unique_suffix` |

## Reused for production

Production runs this folder with `env/prod/07-models.tfvars`: approved models, `DataZoneStandard` or provisioned capacity, more tokens per minute, `openai_allowed_ips = []`.
