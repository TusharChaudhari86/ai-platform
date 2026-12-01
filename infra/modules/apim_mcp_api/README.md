# Module: apim_mcp_api

One APIM API per MCP server (plan D14), each routed to mcp-gateway.

## What it guarantees

- Policy order: kill switch, token, permission (`mcp.invoke` or `MCP.Invoke.All`), block list by caller or server.
- The verified caller is passed on in `x-aiplat-*` headers and the caller's token is removed before the request leaves APIM.

Used by: `env/gateway`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/apim_mcp_api
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
