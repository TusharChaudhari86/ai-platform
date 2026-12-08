# Stack: gateway (environment)

What the environment's APIM publishes.

| Item | Name | Notes |
|---|---|---|
| Role assignments | — | APIM's identity: Cognitive Services OpenAI User on the model account (direct LLM path, when `mcp_gateway_url` is not set); Event Hubs Data Sender on `evh-llm-requests` only |
| Named values | `kill-switch-global`, `kill-switch-blocklist` | Kill switch (plan D13). Created once, then changed only by operators |
| LLM API | `/ai/llm` | Entra token, permission, model access, token limit, then with `mcp_gateway_url` set (DEV): the token exchanged for a server token and the call sent to mcp-gateway, which calls Azure OpenAI (plan D26); otherwise Azure OpenAI with APIM's identity. Audit to `evh-llm-requests`. Only `POST` chat completions and embeddings are published; stateful routes (files, batches, assistants, responses) return 404, and `store` is forced to `false` |
| Federated credential | `apim-token-exchange` on the platform API | Trusts APIM's identity `id-aiplat-apim-<env>-<region>`; no secret |
| MCP APIs | `/ai/mcp/<server>` | One per entry in `mcp_servers`; a server without `backend_url` goes to the governance gateway, `<mcp_gateway_url>/mcp/<server>` (DEV: `platform-tools`). Front token checked, rate limit (`mcp_calls_per_minute`), front token exchanged for a server token for `api://aiplat-mcp-gateway-<env>`, sent to `mcp-gateway` with `x-client-app` and `x-correlation-id`; streamed |

Needs: `apim`, `data`, `identity`; for MCP calls also `aks` and a backend.

The output `service` holds what the `mcp-gateway` repository's `deploy/deploy.sh` needs (names and IDs, no secrets). Apply this stack after the gateway runs: with `mcp_gateway_url` set, LLM calls go to it.

## MCP tokens (sequence diagram)

| Caller | Front token (to APIM) | Server token (APIM to mcp-gateway) | How APIM gets it |
|---|---|---|---|
| User | `aud` platform API, `scp mcp.invoke`, `groups` (access groups) | `aud` mcp-gateway API, `scp mcp.forward`, `groups` (access groups granting MCP servers), `oid` = the user, `azp` = platform API | On-behalf-of |
| App | `aud` platform API, `roles MCP.Invoke.<server>` (plan D25) | `aud` mcp-gateway API, `roles MCP.Forward.All`, `azp` = platform API | Client credentials as the platform API; the app is named in `x-client-app` |

A `check` fails the plan if a server in `mcp_servers` is missing from `platform_resources` in `access.tfvars`: no app could hold its role.

APIM signs both requests with its user-assigned identity (federated credential), so no secret exists. If Entra refuses, APIM answers 403 and nothing reaches mcp-gateway. mcp-gateway must verify every server token itself (signature, issuer, audience, `azp`, scope and access group, or role for apps) before doing anything else.

## Access groups (plan D24)

A user reaches a model or MCP server only if their token's `groups` claim holds an access group that grants it (`environments/<env>/access.tfvars`, groups created by `identity`). APIM checks it on both paths before anything else; for MCP the stand-in checks the server token's groups again. Otherwise 403 `You have no access to model '<model>'` or `... MCP server <server>`. App tokens are decided by their app roles. This stack looks the groups up by name, so `identity` must be applied first.

```bash
# from infra/: grant, then revoke (takes effect with the user's next token)
stacks/env/identity/grant_access.py dev jdoe@your-organisation LLM,MCP
stacks/env/identity/grant_access.py dev jdoe@your-organisation LLM --remove
```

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

`mcp-gateway` is service code outside this repo and does not exist yet. `deploy-stub.sh` runs a stand-in on AKS: **Envoy** doing the gateway's first step (verify the server token), in front of an **echo server**:

```bash
stacks/env/gateway/deploy-stub.sh dev apply
stacks/env/gateway/deploy-stub.sh dev delete
```

- Envoy checks Entra's signature, issuer, expiry, audience (mcp-gateway API), `azp` (platform API), and `mcp.forward` with an access group that grants `echo` (user) or `MCP.Forward.All` (app); otherwise 401 or 403. `deploy-stub.sh` fills in the groups from the `stub` output; redeploy after changing which groups grant `echo`. It fetches Entra's keys before it accepts traffic.
- Envoy removes the token, then passes `x-token-aud`, `x-token-azp`, `x-token-oid`, `x-token-scp`, `x-token-roles`, `x-token-groups` to the echo server so tests can see what was verified. Envoy sends list claims (`roles`, `groups`) as base64-encoded JSON.
- It copies `echo-server:0.9.2` and `envoy:v1.39.6` into the zone registry on first use.
- It runs with **no Azure identity and no Kubernetes token**, non-root, read-only, with the echo server's file, environment and host features off.
- Internal load balancer at the address in `mcp_servers.echo`; a network policy admits only the APIM subnet, and only Envoy's port.
- The record, policy, credential, call and inspect steps of the diagram belong to the real mcp-gateway service.
- AKS creates a second load balancer for it, about USD 0.60 a day; delete the stand-in when not testing.

## Logs (logging plan)

Both APIs include the `aiplat-edge-event` policy fragment at every exit, so each request produces exactly one edge event (authentication, token exchange, authorization, token usage) on its path's audit hub; log-ingest (repository `mcp-gateway`) writes it to `AiplatEdge_CL`. `log_user_upn` and `log_client_ip` (on in DEV) add personal data to the events.

End-to-end check, after `deploy/deploy.sh dev` in `mcp-gateway` and `onboarding/test-app.sh dev` (for the app secret):

```bash
# from infra/; about 10 minutes, most of it waiting for ingestion
stacks/env/gateway/test-logging.py dev
# without the rate limit, token limit and kill switch scenarios
stacks/env/gateway/test-logging.py dev --skip-slow
```

It switches the global kill switch on for a few seconds and adds you to (then removes you from) an access group you are not in.

## Try it

```bash
URL=https://apim-aiplat-dev-eus.azure-api.net
TOKEN=$(az account get-access-token --scope api://aiplat-platform-api-dev/llm.invoke --query accessToken -o tsv)

# LLM: 200 with the model's answer; 401 without a token
curl -s -X POST "$URL/ai/llm/v1/chat/completions" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"model":"gpt-5-mini","messages":[{"role":"user","content":"Say hello in five words."}],"max_completion_tokens":200}' | jq '.choices[0].message.content, .usage'

# MCP: every check of the diagram's token path, with your user token
stacks/env/gateway/test-mcp.sh dev

# Kill switch: 503 for everyone while on (takes up to 30 seconds either way)
az apim nv update -g rg-aiplat-dev-eus --service-name apim-aiplat-dev-eus --named-value-id kill-switch-global --value true -o none
az apim nv update -g rg-aiplat-dev-eus --service-name apim-aiplat-dev-eus --named-value-id kill-switch-global --value false -o none
```

| Symptom | Cause |
|---|---|
| 403 `does not grant ...` | Token lacks the scope or app role for that path |
| 500 `PermissionDenied` from the model | APIM's role assignment has not propagated yet |
| 500 or 504 on MCP | Stand-in not deployed, or AKS stopped |
| 403 `You have no access to model ...` or `... MCP server ...` | No access group in the token grants it: add the user with `grant_access.py`, then get a new token (the old one keeps its groups until it expires, about 1 hour) |
| 403 `too many groups` | Token has a group overage (`_claim_names`); keep `group_membership_claims = ["ApplicationGroup"]` |
| MCP 403 with `entraCode` 70021 or 700213 | Federated credential missing or not matching APIM's identity; apply `gateway` again |
| MCP 502 `Could not obtain a token` | Entra unreachable from APIM |
| MCP 401 from the stand-in | Envoy could not verify the server token: wrong audience or issuer in the stand-in; run `deploy-stub.sh` again after `identity` changes |
| MCP 429 | More than `mcp_calls_per_minute` calls in a minute from one caller |
| No audit records | Event Hubs does not admit the APIM subnet (`data`), or the role has not propagated |
