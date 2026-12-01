# Stack: gateway (environment)

What the environment's APIM publishes.

| Item | Name | Notes |
|---|---|---|
| Role assignments | — | APIM's identity: Cognitive Services OpenAI User on the model account; Event Hubs Data Sender on `evh-llm-requests` only |
| Named values | `kill-switch-global`, `kill-switch-blocklist` | Kill switch (plan D13). Created once, then changed only by operators |
| LLM API | `/ai/llm` | Entra token, permission, token limit, Azure OpenAI with APIM's identity, audit to `evh-llm-requests`. Only `POST` chat completions and embeddings are published; stateful routes (files, batches, assistants, responses) return 404, and `store` is forced to `false` |
| MCP APIs | `/ai/mcp/<server>` | One per entry in `mcp_servers`; routed to `mcp-gateway` with the caller in `x-aiplat-*` headers and its token removed |

Needs: `apim`, `data`, `identity`; for MCP calls also `aks` and a backend.

Values: `environments/<env>/gateway.tfvars`.

## Deploy

```bash
# from infra/
./tf dev gateway test
./tf dev gateway plan
./tf dev gateway apply
./tf dev gateway output
```

`plan` saves the plan; `apply` applies only that saved plan.

## The mcp-gateway stand-in

`mcp-gateway` is service code outside this repo and does not exist yet. `deploy-stub.sh` runs an echo server on AKS in its place, so the APIM, VNet and AKS path can be tested:

```bash
stacks/env/gateway/deploy-stub.sh dev apply
stacks/env/gateway/deploy-stub.sh dev delete
```

- It copies `echo-server:0.9.2` into the zone registry on first use.
- It runs with **no Azure identity and no Kubernetes token**, non-root, read-only, with the echo server's file, environment and host features off.
- Internal load balancer at the address in `mcp_servers.echo`; a network policy admits only the APIM subnet.
- AKS creates a second load balancer for it, about USD 0.60 a day; delete the stand-in when not testing.

## Try it

```bash
URL=https://apim-aiplat-dev-eus.azure-api.net
TOKEN=$(az account get-access-token --scope api://aiplat-platform-api-dev/llm.invoke --query accessToken -o tsv)

# LLM: 200 with the model's answer; 401 without a token
curl -s -X POST "$URL/ai/llm/v1/chat/completions" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"model":"gpt-5-mini","messages":[{"role":"user","content":"Say hello in five words."}],"max_completion_tokens":200}' | jq '.choices[0].message.content, .usage'

# MCP: the stand-in echoes the request with the x-aiplat-* headers and no Authorization header
curl -s -X POST "$URL/ai/mcp/echo/mcp" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | jq '{headers: .request.headers, body: .request.body}'

# Kill switch: 503 for everyone while on (takes up to 30 seconds either way)
az apim nv update -g rg-aiplat-dev-eus --service-name apim-aiplat-dev-eus --named-value-id kill-switch-global --value true -o none
az apim nv update -g rg-aiplat-dev-eus --service-name apim-aiplat-dev-eus --named-value-id kill-switch-global --value false -o none
```

| Symptom | Cause |
|---|---|
| 403 `does not grant ...` | Token lacks the scope or app role for that path |
| 500 `PermissionDenied` from the model | APIM's role assignment has not propagated yet |
| 500 or 504 on MCP | Stand-in not deployed, or AKS stopped |
| No audit records | Event Hubs does not admit the APIM subnet (`data`), or the role has not propagated |
