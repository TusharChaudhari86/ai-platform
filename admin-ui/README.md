# admin-ui

Local admin UI and reconciler for the AI platform's Entra and APIM
configuration. Runs on the operator's laptop with the operator's own
`az login`; nothing of it runs in Azure. Terraform procures the resources
(`../infra`); this tool owns everything configured on top of them.

Status: config and contract in place; the reconciler and UI are being built
(plan phase e).

## Files

```text
config/<env>/platform.yaml   base config: platform/gateway/VDI apps, APIM limits, logging, backend allowlist (local only)
config/<env>/access.yaml     what the UI edits: access groups and members, MCP servers, models, apps (local only)
config.example/<env>/        the same files with placeholder owners, committed
state/<env>/outputs.json     written after each Apply: IDs other tools read (local only)
state/applied/<env>/<ts>.json  live state after each Apply (local only)
```

`config/` and `state/` are git-ignored: they hold owner e-mails and object IDs.
Start a new environment by copying `config.example/<env>/` to `config/<env>/`
and setting the real owners.

## outputs.json contract

Read by `infra/stacks/env/identity/grant_access.py`, `infra/stacks/env/gateway/`
scripts and `mcp-gateway/deploy/deploy.sh`. IDs and names only, no secrets.

```json
{
  "environment": "dev",
  "tenant_id": "<guid>",
  "platform_api": {"client_id": "<guid>", "identifier_uri": "api://aiplat-platform-api-dev"},
  "gateway_api":  {"client_id": "<guid>", "identifier_uri": "api://aiplat-mcp-gateway-dev"},
  "vdi_client_id": "<guid>",
  "groups": {
    "MCP": {"display_name": "RES-AIPLAT-DEV-MCP", "object_id": "<guid>", "description": "...",
            "llm_models": [], "mcp_servers": ["echo", "platform-tools"], "sso_apps": []}
  },
  "mcp_servers": {"echo": {"backend_url": "http://10.20.0.250", "path": "ai/mcp/echo", "group_ids": ["<guid>"]}},
  "models": {"gpt-5-mini": {"group_ids": ["<guid>"]}},
  "apps": {"sample-app": {"name": "aiplat-sample-app-dev", "client_id": "<guid>", "owner": "...", "kind": "background"}},
  "kill_switch": {"global": "kill-switch-global", "blocklist": "kill-switch-blocklist"},
  "rate_limits": {"llm_tokens_per_minute": 1000, "mcp_calls_per_minute": 60},
  "llm_path": "ai/llm"
}
```
