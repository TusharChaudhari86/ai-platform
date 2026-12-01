# Module: entra_platform_api

The Entra objects callers authenticate against: the platform API registration and the public client for developer tools.

## What it guarantees

- Delegated scopes `llm.invoke`, `mcp.invoke` (user tokens, `scp`); app roles `LLM.Invoke.All`, `MCP.Invoke.All` (app tokens, `roles`), plan D15.
- Assignment required: only assigned users and apps get a token.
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
