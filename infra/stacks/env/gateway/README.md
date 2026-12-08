# Stack: gateway (environment)

APIM's rights on Azure resources, and the address of the governance gateway.
Terraform procures only: **what APIM publishes** (LLM API, one API per MCP
server, policies, loggers, the edge-event fragment, the kill-switch named
values) and **every Entra object** (platform API, mcp-gateway API, VDI client,
access groups, app roles, onboarded apps, the APIM token-exchange federated
credential) are owned by the local admin UI's reconciler,
[`ai-platform/admin-ui`](../../../../admin-ui), from
`admin-ui/config/<env>/{platform,access}.yaml`.

| Item | Name | Notes |
|---|---|---|
| Role assignments | — | APIM's system identity: Cognitive Services OpenAI User on the model account (direct LLM path, when `mcp_gateway_url` is not set); Event Hubs Data Sender on `evh-llm-requests` and `evh-mcp-exchanges` (edge events) |
| Variable | `mcp_gateway_url` | Internal load balancer address of mcp-gateway (DEV `http://10.20.0.251`); the reconciler routes APIM to it, the mcp-gateway chart binds to it |

Needs: `apim`, `data`.

Outputs, IDs and endpoints only:

- `reconciler`: APIM (ID, name, gateway URL, identities), the gateway address, the audit hubs, the model endpoint and the Entra naming convention, for the admin UI.
- `service`: what the `mcp-gateway` repository's `deploy/deploy.sh` needs from Azure (names and IDs, no secrets). Entra IDs come from the reconciler's `admin-ui/state/<env>/outputs.json`.
- `stub`, `test`: Azure side of `deploy-stub.sh` and `test-mcp.sh`; both read the rest from the reconciler's outputs file.

Order on a new environment: Terraform stacks, then Plan and Apply in the admin UI, then `deploy/deploy.sh` in `mcp-gateway`.

## Access (plan D24, D25)

The admin UI writes each access group's grants into the APIM policies: a user
reaches a model or MCP server only if their token's `groups` claim holds a
group that grants it; an app only with its app role (`LLM.Invoke.<model>`,
`MCP.Invoke.<server>`). APIM is the only place grants are checked; mcp-gateway
trusts APIM for them (it still verifies every server token). Add or remove
members in the admin UI, or:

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

- Envoy checks Entra's signature, issuer, expiry, audience (mcp-gateway API), `azp` (platform API), and `mcp.forward` with an access group that grants `echo` (user) or `MCP.Forward.All` (app); otherwise 401 or 403. `deploy-stub.sh` fills in the groups from the reconciler's outputs file; redeploy after changing which groups grant `echo`. It fetches Entra's keys before it accepts traffic.
- Envoy removes the token, then passes `x-token-aud`, `x-token-azp`, `x-token-oid`, `x-token-scp`, `x-token-roles`, `x-token-groups` to the echo server so tests can see what was verified. Envoy sends list claims (`roles`, `groups`) as base64-encoded JSON.
- With a zone registry it copies `echo-server:0.9.2` and `envoy:v1.39.6` into it on first use; without one (DEV) AKS pulls them from Docker Hub.
- It runs with **no Azure identity and no Kubernetes token**, non-root, read-only, with the echo server's file, environment and host features off.
- Internal load balancer at the `echo` server's backend address in `access.yaml` (an entry of `approved_mcp_backends`); a network policy admits only the APIM subnet, and only Envoy's port.
- The record, policy, credential, call and inspect steps of the diagram belong to the real mcp-gateway service.
- AKS creates a second load balancer for it, about USD 0.60 a day; delete the stand-in when not testing.

## Logs (logging plan)

Both APIs (published by the reconciler) include the `aiplat-edge-event` policy fragment at every exit, so each request produces exactly one edge event (authentication, token exchange, authorization, token usage) on its path's audit hub; log-ingest (repository `mcp-gateway`) writes it to `AiplatEdge_CL`. `log_user_upn` and `log_client_ip` in `platform.yaml` (on in DEV) add personal data to the events.

End-to-end check, after `deploy/deploy.sh dev` in `mcp-gateway`. The background app's client secret is added by hand to Key Vault as `sample-app-client-secret` (nothing creates secrets automatically):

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
| 403 `You have no access to model ...` or `... MCP server ...` | No access group in the token grants it: add the user in the admin UI (or `grant_access.py`), then get a new token (the old one keeps its groups until it expires, about 1 hour) |
| 403 `too many groups` | Token has a group overage (`_claim_names`); keep the platform API's `groupMembershipClaims` at `ApplicationGroup` (`platform.yaml`) |
| MCP 403 with `entraCode` 70021 or 700213 | Federated credential missing or not matching APIM's identity; Apply in the admin UI again |
| MCP 502 `Could not obtain a token` | Entra unreachable from APIM |
| MCP 401 from the stand-in | Envoy could not verify the server token: wrong audience or issuer in the stand-in; run `deploy-stub.sh` again after Entra changes |
| MCP 429 | More than `mcp_calls_per_minute` (`platform.yaml`) calls in a minute from one caller |
| No audit records | Event Hubs does not admit the APIM subnet (`data`), or the role has not propagated |
