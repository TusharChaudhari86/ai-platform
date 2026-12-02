# Module: entra_platform_api

The Entra objects callers authenticate against: the platform API registration and the public client for developer tools.

## What it guarantees

- Delegated scopes `llm.invoke`, `mcp.invoke` (user tokens, `scp`); app roles `LLM.Invoke.<model>` and `MCP.Invoke.<server>`, one per entry in `llm_models` and `mcp_servers` (app tokens, `roles`), plans D15 and D25. The 5.2 roles `LLM.Invoke.All` and `MCP.Invoke.All` are kept disabled, because Entra deletes only disabled roles.
- Assignment required: only assigned users, apps and access-group members get a token.
- Access groups (`assigned_group_ids`, from `res_groups`) are assigned by key and appear in the token's `groups` claim (`ApplicationGroup` by default: only groups assigned to this API, so no overage from unrelated groups). APIM decides per model and MCP server from that claim.
- Scope and role IDs derive from their names, so re-creating the app keeps them.
- Azure CLI pre-authorization is off unless asked for.

Used by: `env/identity`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/entra_platform_api
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
