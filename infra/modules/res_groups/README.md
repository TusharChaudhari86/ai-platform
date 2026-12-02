# Module: res_groups

Access groups (RES): one Entra security group per key, `<prefix>-<KEY>` (for example `RES-AIPLAT-DEV-LLM`), granting its members the model deployments, MCP servers and SSO frontends listed for it.

## What it guarantees

- `create = true` (stack `env/identity`) creates the groups as security groups owned by the operators; a second group with the same name is refused.
- `create = false` (stacks `env/gateway` and `env/onboarding`) looks the groups up by name; the plan fails if one is missing, so the identity stack must be applied first.
- Membership is never managed here: the access request process (SailPoint in production, `stacks/env/identity/grant-access.py` in DEV) adds and removes members, and an apply leaves them alone.
- The group description lists what the group grants, so requesters and approvers see it.
- Outputs per model, MCP server and SSO app the IDs of the groups that grant it; APIM, mcp-gateway and Entra app assignments are built from them.

Used by: `env/identity`, `env/gateway`, `env/onboarding`.

## Inputs and outputs

See `variables.tf` and `outputs.tf`; every variable has a description and, where a wrong value is possible, a validation.

## Test

```bash
# from infra/
scripts/check.sh test modules/res_groups
```

Tests use a mocked provider: no Azure sign-in, nothing is created.
