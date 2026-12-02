# Module: app_onboarding

Onboarding from manifests (plan D2): each YAML file becomes app role grants on the platform API.

## What it guarantees

- `llm: true` grants `LLM.Invoke.All`; a non-empty `mcp_servers` grants `MCP.Invoke.All`.
- `client_id` apps are looked up; `create_registration: true` (test fixtures only) are registered by the platform.
- A `check` rejects manifests without a lowercase name, an owner email, or exactly one of `client_id` and `create_registration`.
- `sso_redirect_uris` makes the app an SSO frontend: delegated scopes mirroring its roles (`llm.invoke`, `mcp.invoke`) with admin consent; fixtures also get the redirect URIs and API permissions on their registration. Apps with their own registration add those themselves. Redirects must be `https://` or `http://localhost`.
- SSO frontends the platform registers require assignment; the access groups that grant them (`sso_group_ids`, from `res_groups`) are assigned, so only their members can sign in. A grant for an app without `sso_redirect_uris` fails the plan.
- No client secret is ever created here.

Used by: `env/onboarding`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/app_onboarding
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
