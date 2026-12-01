# Stage 13: APIM LLM API

Publishes the LLM path (plan D1): callers send an Entra token to APIM, APIM checks it and calls Azure OpenAI with its own identity.

Endpoint: `https://apim-aiplat-nonprod-eus-tdc.azure-api.net/ai/llm/...`, the Azure OpenAI path after `/openai`. For example `/ai/llm/v1/chat/completions` reaches `https://oai-aiplat-dev-eus-tdc.openai.azure.com/openai/v1/chat/completions`.

| Item | Name | Notes |
|---|---|---|
| Named value | `kill-switch-global` | `true` returns 503 to everyone (plan D13). Terraform creates it with `false` and then never changes it |
| Named value | `kill-switch-blocklist` | Comma-separated client IDs to refuse with 403. Starts as `none` |
| Logger | `llm-audit` | To the `llm-requests` hub, with APIM's managed identity; no connection string |
| Backend | `openai` | `https://oai-aiplat-dev-eus-tdc.openai.azure.com/openai` |
| API | `llm` | Path `ai/llm`, HTTPS only, no subscription key; `POST` and `GET` on any path |
| Policy | `policies/llm.xml.tftpl` | See below |

## What the policy does, in order

1. **Kill switch:** if `kill-switch-global` is `true`, return 503.
2. **Token:** valid Entra token from this tenant for the platform API (`aud` is its client ID or `api://aiplat-dev-platform-api`), else 401.
3. **Permission:** users need `llm.invoke` in `scp`, apps `LLM.Invoke.All` in `roles`, else 403 (plan D15).
4. **Block list:** caller's client ID (`azp`) in `kill-switch-blocklist`: 403.
5. **Token limit:** `llm_tokens_per_minute` per caller (1,000 in DEV, the whole deployment's capacity).
6. **Backend:** Azure OpenAI with APIM's managed identity; the caller's token never reaches it.
7. **Audit:** every response (and every error) is sent to `llm-requests`: time, request ID, caller, user, path, status, token usage.

## Test without Azure

```bash
terraform init -backend=false
# 5 passed, mocked providers
terraform test
```

## Plan and apply

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/13-apim-llm.tfstate"
# must be dev/13-apim-llm.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/13-apim-llm.tfvars -out=tfplan
terraform apply tfplan
```

Expect 8 to create.

## Try it

```bash
URL=https://apim-aiplat-nonprod-eus-tdc.azure-api.net/ai/llm/v1/chat/completions
TOKEN=$(az account get-access-token --scope api://aiplat-dev-platform-api/llm.invoke --query accessToken -o tsv)

# 200 with the model's answer
curl -s -X POST "$URL" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"model":"gpt-5-mini","messages":[{"role":"user","content":"Say hello in five words."}],"max_completion_tokens":200}' | jq '.choices[0].message.content, .usage'

# 401 without a token
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$URL" -d '{}'

# Kill switch on: 503 for everyone; then off again
APIM="-g rg-aiplat-nonprod-shared-eus --service-name apim-aiplat-nonprod-eus-tdc"
az apim nv update $APIM --named-value-id kill-switch-global --value true -o none
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$URL" -H "Authorization: Bearer $TOKEN" -d '{}'
az apim nv update $APIM --named-value-id kill-switch-global --value false -o none

# Audit records reached Event Hubs (count over the last 30 minutes)
az monitor metrics list --resource "$(az eventhubs namespace show -g rg-aiplat-dev-eus --name evhns-aiplat-dev-eus-tdc --query id -o tsv)" \
  --metric IncomingMessages --interval PT1M --offset 30m --filter "EntityName eq 'llm-requests'" --aggregation Total -o json \
  | jq '[.value[0].timeseries[]?.data[]?.total // 0] | add'
```

Named value changes take effect within about 30 seconds.

## If something goes wrong

| Symptom | Cause |
|---|---|
| 401 with a token | Token is for another audience (use the `--scope` above), or from another tenant |
| 403 `does not grant llm.invoke` | User token without the scope, or app token without the `LLM.Invoke.All` role (stage 16 grants it) |
| 429 | Token limit reached; wait a minute |
| 500 `PermissionDenied` from the backend | APIM's identity lacks Cognitive Services OpenAI User (stage 12), or the role has not propagated |
| 403 from the backend mentioning the network | Azure OpenAI's firewall does not admit the APIM subnet (stage 7) or the subnet lacks the service endpoint (stage 2) |
| No audit records | APIM's identity lacks Event Hubs Data Sender on `llm-requests` (stage 12), or Event Hubs does not admit the APIM subnet (stage 6) |
| `ManagementApiRequestFailed` on plan | Developer tier management endpoint briefly unavailable; retry in a few minutes |

## Reused for production

Production runs this folder with `env/prod/13-apim-llm.tfvars`: limits per tier, and the same policy.
