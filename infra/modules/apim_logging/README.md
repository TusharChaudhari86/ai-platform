# Module: apim_logging

Edge events for the AI platform's APIM (logging plan L4): exactly one CloudEvent (`com.aiplat.edge.request.v1`) per LLM or MCP request, with authentication, token exchange, authorization and (LLM) token usage.

## What it creates

- Loggers `llm-audit` (to `evh-llm-requests`) and `mcp-audit` (to `evh-mcp-exchanges`), with APIM's managed identity. APIM needs `Azure Event Hubs Data Sender` on both hubs (granted in the `gateway` stack).
- Policy fragment `aiplat-edge-event`. The LLM and MCP policies include it before every `return-response` (which ends the pipeline, so neither `outbound` nor `on-error` would run), at the end of `outbound` and in `on-error`; a variable makes it send only once.

## What the event never holds

Tokens, the `Authorization` header, the exchange assertion, Entra error messages (only the code), prompts or completions (only the model's `usage` block is read). The user's principal name and client IP only with `log_user_upn` and `log_client_ip` (personal data).

Used by: `env/gateway`.

## Test

```bash
# from infra/
scripts/check.sh test modules/apim_logging
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
