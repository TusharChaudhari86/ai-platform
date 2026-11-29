# Stage 11: Entra

**Status:** planned. The code is written after stage 10 is applied and checked; names and settings below are the intended design and may change then.

Creates the Entra objects that every caller authenticates against. Tenant-wide, not in a resource group; names carry the environment.

| Object | Name in DEV | Notes |
|---|---|---|
| App registration | `aiplat-dev-platform-api` | Platform API; identifier URI `api://aiplat-dev-platform-api` |
| Delegated scopes | for example `llm.invoke`, `mcp.invoke` | User tokens carry them in `scp` (plan D15) |
| App roles | for example `LLM.Invoke`, `MCP.Invoke` | App tokens carry them in `roles` |
| VDI client registration | `aiplat-dev-vdi-client` | Developer tools on VDI |
| Groups | from tfvars | Who may use the platform |

The Claude connector client is deferred with Front Door (plan D9).

## Depends on

Nothing in Azure. Uses the `azuread` provider; whoever applies needs the Application Administrator or Cloud Application Administrator role. Tests open item G7 (connector sign-in).

## Decide at this stage

| Input | Notes |
|---|---|
| User consent | Whether the tenant blocks it; if so, an admin grants consent for the VDI client |
| Groups | Existing groups or new ones |
