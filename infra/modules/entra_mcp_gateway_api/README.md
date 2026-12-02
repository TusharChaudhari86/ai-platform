# Module: entra_mcp_gateway_api

The Entra registration mcp-gateway's server tokens are issued for. A caller's token for the platform API ends at APIM; APIM exchanges it for a token for this API and sends only that to mcp-gateway, which verifies it before doing anything else.

## What it guarantees

- Delegated scope `mcp.forward` (admin consent only) for users' server tokens, obtained by on-behalf-of.
- App role `MCP.Forward.All` for app callers' server tokens: APIM obtains them as the forwarder (client credentials), because on-behalf-of works only for user tokens.
- Access groups (`assigned_group_ids`, the groups granting MCP servers) are assigned and appear in users' server tokens' `groups` claim (`ApplicationGroup` by default). Entra issues on-behalf-of tokens for this API to unassigned users too ("assignment required" does not stop delegated tokens for an API; tested), so mcp-gateway decides from the groups claim which servers a user may reach, and APIM checks the same groups on the caller's token first.
- Assignment required: only assigned apps (the forwarder) get app-only tokens.
- Only the forwarder (the platform API) is pre-authorized and admin-consented, so no consent prompt appears.
- v2 tokens: the audience is the client ID and the issuer is `https://login.microsoftonline.com/<tenant>/v2.0`.
- Scope and role IDs derive from their names, so re-creating the app keeps them.

Used by: `env/identity`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/entra_mcp_gateway_api
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
