# Module: apim_mcp_api

One APIM API per MCP server (plan D14), each routed to mcp-gateway.

## What it guarantees

- Policy order: kill switch, front token, permission (`mcp.invoke`, or the app role `MCP.Invoke.<server>` for this server, plan D25), block list by caller or server, access group, rate limit per caller app and user, then the token exchange.
- Access groups (RES): a user token needs, in its `groups` claim, one of the groups `server_group_ids` lists for the server; otherwise 403 before any token exchange. A server without an entry is closed to users. A token whose groups did not fit (`_claim_names`, overage) is refused. App tokens need the role `MCP.Invoke.<server>` for this server (plan D25).
- The caller's front token ends at APIM. APIM exchanges it at Entra for a **server token** for the mcp-gateway API: on-behalf-of for user tokens, client credentials as the platform API for app tokens (on-behalf-of works only for user tokens).
- No secret: APIM signs the exchange with its user-assigned managed identity, which the platform API trusts as a federated credential.
- Fails closed: Entra unreachable gives 502; exchange refused gives 403 with Entra's error code only. Nothing is forwarded without a server token.
- Every exit (each refusal, the end of `outbound`, `on-error`) includes the edge-event fragment of the `apim_logging` module: one event per request to `evh-mcp-exchanges` (logging plan L4).
- Server tokens are cached for at most 5 minutes (per front token for users, one for apps).
- mcp-gateway receives `Authorization` (server token), `x-client-app` (calling app), `x-correlation-id` (APIM's request ID, also returned to the caller) and `x-aiplat-mcp-server`. Caller-supplied `x-aiplat-caller-id`, `x-aiplat-user-id` and `x-token-*` headers are removed.
- Responses are streamed (`buffer-response="false"`), with a 240-second timeout.

Used by: `env/gateway`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/apim_mcp_api
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
