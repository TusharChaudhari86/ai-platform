# Stage 5: Key Vault

**Status:** planned. The code is written after stage 4 is applied and checked; names and settings below are the intended design and may change then.

Creates DEV's Key Vault. It will hold the credentials `mcp-gateway` uses to call upstream MCP servers (plan D8). No secrets are written by Terraform.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Key Vault | `kv-aiplat-dev-eus-tdc` | `rg-aiplat-dev-eus` | Standard tier |

## Settings

- Azure RBAC authorization only; no access policies.
- Purge protection on. A deleted vault keeps its name for the soft-delete period.
- Public network access off by default; DEV may allow your IP so you can add secrets from the laptop.
- You get Key Vault Secrets Officer; `mcp-gateway` gets Secrets User in stage 12.

## Depends on

Stage 1 (DEV group). Provider `Microsoft.KeyVault` registered.

## Decide at this stage

| Input | Default |
|---|---|
| Soft-delete retention | 7 days in DEV, 90 in production |
| Allow your IP | Yes in DEV |
