# local

Runs the platform's request path on a laptop: no Azure, no Docker. Use it to check the design's runtime rules before anything is applied. It does not replace the DEV sandbox; see "What it cannot tell you".

```text
caller ──► APIM stand-in ──► mcp-gateway stand-in ──► upstream MCP stubs (servicenow, jira)
             │                 │  ├─► Varonis stub
             │                 │  └─► local Event Hubs files, outbox files
             └──► Azure OpenAI stub (LLM path, D1)
mock Entra: signing key, JWKS, tokens for five personas
```

Every hop is an in-process ASGI call, so tests need no ports.

## Run it

```bash
python3.11 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python -m pytest        # 77 scenario tests
.venv/bin/python smoke.py         # 17 scenarios over real HTTP on 127.0.0.1
.venv/bin/python run_local.py     # serve on http://127.0.0.1:8080 and try it yourself
```

`../scripts/dev/test_local.sh` runs everything that needs no Azure: Terraform tests and validate, script tests, the spike tests, this harness and the smoke run. Add `--skip-terraform` for the Python checks only.

### Manual session

```bash
TENANT=00000000-0000-4000-8000-00000000000a
TOKEN=$(curl -s -d persona=vdi-user http://127.0.0.1:8080/entra/$TENANT/oauth2/v2.0/token | jq -r .access_token)

curl -s -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_ticket","arguments":{"id":"INC1"}}}' \
  http://127.0.0.1:8080/dev/ai/mcp/jira

J='Content-Type: application/json'
curl -s -H "$J" -d '{"kill_switch":"on"}'      http://127.0.0.1:8080/_local/state  # flip the kill switch
curl -s -H "$J" -d '{"varonis_delay":1}'       http://127.0.0.1:8080/_local/state  # slow Varonis past 500 ms
curl -s -H "$J" -d '{"event_hubs_down":true}'  http://127.0.0.1:8080/_local/state  # force the outbox
curl -s -H "$J" -d '{}' http://127.0.0.1:8080/_local/outbox/replay
```

Captured events land in `.data/event-hubs/*.jsonl` and `.data/outbox/` (git-ignored).

Personas: `vdi-user` and `power-user` (shared VDI client, delegated), `llm-only-user` (no `mcp.invoke`), `chatbot-app` (app-only, `Mcp.Invoke`), `unassigned-app` (no roles).

## What each piece stands in for

| File | Stands in for | Follows |
|---|---|---|
| [harness/apim_sim.py](harness/apim_sim.py) | The platform APIs in APIM | `modules/apim_ai_gateway/policies/*.tftpl`, step by step |
| [harness/mcp_gateway.py](harness/mcp_gateway.py) | `mcp-gateway` on AKS | Plan D7, D8, D12, D13, §4 |
| [harness/mock_entra.py](harness/mock_entra.py), [harness/tokens.py](harness/tokens.py) | Entra ID and `validate-azure-ad-token` | Plan D15 |
| [harness/audit.py](harness/audit.py) | Event Hubs and the blob outbox | Plan §4, §9.2 |
| [harness/stubs.py](harness/stubs.py) | ServiceNow/Jira MCP servers, Varonis Atlas, Azure OpenAI | |
| [harness/stack.py](harness/stack.py) | Wiring | |

## What the tests cover

| Rule | Tests |
|---|---|
| Token: signature, tenant, issuer, audience, expiry, v2 | `test_apim_mcp.py` |
| Caller-supplied `X-Aiplat-*` headers dropped | `test_apim_mcp.py` |
| `mcp.invoke` for users, `Mcp.Invoke` for apps (D15) | `test_apim_mcp.py` |
| Rate limit per user on a shared client, per app by client ID | `test_rate_limits.py` |
| Calls that skip APIM refused by the gateway | `test_apim_mcp.py` |
| Kill switch: global, per client ID, per server; MCP refusals captured, LLM refusals logged (D13) | `test_kill_switch.py` |
| Server entitlement, on-behalf-of needs a user, vendor secret from the vault | `test_gateway_policy.py` |
| Varonis on arguments and results; timeout read open, write and unclassified closed, error never open (D12) | `test_gateway_policy.py` |
| Request captured before checks (including malformed and batch bodies), response after, no tokens or secrets in events (D7) | `test_capture.py` |
| Upstream errors and non-JSON replies become a recorded 502 | `test_gateway_policy.py` |
| Event stream retry, outbox fallback, ordered replay, 503 when both are down | `test_capture.py` |
| LLM tiers, token limit, APIM identity to the model, metadata-only audit (D1) | `test_llm.py` |

## Findings so far

1. **LLM token budget is shared by all VDI users.** The plan keys `llm-token-limit` on client ID (§9.4). Every VDI user signs in through one public client, so one heavy user can exhaust the budget for everyone on VDI, and high-tier users spend the standard users' budget. The MCP rate limit already keys users individually for this reason. `test_finding_delegated_users_share_their_client_token_budget` records current behaviour. Fix to decide: key delegated calls on `oid` (with a per-client ceiling), or keep VDI off the LLM API.
2. **Outbox replay must preserve order.** The first version named outbox files by random ID, and replay sometimes delivered a response before its request. Fixed here with time-ordered names. The real gateway needs the same, or consumers must order by request ID and phase.
3. **A lost LLM audit event does not fail the call.** `log-to-eventhub` is fire-and-forget. The harness counts drops; in Azure only the planned "model calls without a matching platform record" alert would notice.
4. **A write can succeed while the caller sees 503.** If both Event Hubs and the outbox fail after the upstream call, the tool has already run but the call errors (plan §4). Retrying clients may repeat the write. Tool calls are never retried by APIM, but clients can retry; idempotency for write tools is worth raising with server owners.
5. **A Varonis client timeout must count as a timeout.** The first version treated an HTTP client timeout as an error, which fails closed even for reads and breaks D12. The real gateway must map both its own deadline and its HTTP client's timeout to the D12 rule.

## Where the simulation is looser than Azure

- Rate and token limits use fixed one-minute windows; APIM's counting differs, so window-edge behaviour is not proven here.
- Calls that skip APIM are refused only because the `X-Aiplat-Request-Id` header is missing. A direct caller could forge it; the real control is the network path (M3 exit criterion).
- Refusals for an unknown server, a missing request ID or an invalid token happen before capture, because there is no exchange or identity to record. APIM logs hold them.
- A delegated token without `oid` shares one rate-limit bucket with every other such token, as in the policy. Entra always sends `oid` for users.
- Streaming (SSE) responses and token usage from streamed completions are not simulated.

## What it cannot tell you

These need a real tenant or subscription (plan §12):

- Whether the policy XML parses and behaves the same in APIM, and APIM's real rate-limit and token-limit counting.
- Entra consent, assignment-required, identifier URIs per server and connector sign-in (G7).
- Event Hubs Capture into immutable storage with legal hold (G4); Private Link, WAF, RBAC, ABAC conditions, Azure Policy.
- AKS, workload identity federation and the real on-behalf-of exchange.
- Varonis rate limits and latency (G9), and load at the §5.1 figures.
