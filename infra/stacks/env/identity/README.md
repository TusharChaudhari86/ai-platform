# Stack: identity (environment)

The environment's Entra objects: the platform API callers get front tokens for, and the mcp-gateway API APIM gets server tokens for. Tenant-wide, in no resource group; needs the Application Administrator role or higher. It reads nothing from Azure, so it can be applied while AKS is stopped.

| Object | Name in DEV | Notes |
|---|---|---|
| App registration | `aiplat-platform-api-dev` | Platform API, `api://aiplat-platform-api-dev`, v2 tokens |
| Delegated scopes | `llm.invoke`, `mcp.invoke` | User tokens carry them in `scp` (plan D15) |
| App roles | `LLM.Invoke.All`, `MCP.Invoke.All` | App tokens carry them in `roles` |
| Service principal | `aiplat-platform-api-dev` | Assignment required; operators are assigned |
| App registration | `aiplat-vdi-client-dev` | Public client for developer tools, admin consent for both scopes |
| Pre-authorization | Azure CLI | DEV only (`preauthorize_azure_cli = true`) |
| App registration | `aiplat-mcp-gateway-dev` | mcp-gateway API, `api://aiplat-mcp-gateway-dev`, v2 tokens. Scope `mcp.forward` (admin only), app roles `MCP.Forward.All` (apps) and `MCP.Use` (users) |
| Service principal | `aiplat-mcp-gateway-dev` | Operators hold `MCP.Use`, which APIM and mcp-gateway require in a user's server token; the platform API holds `MCP.Forward.All`. Assignment required, which limits app-only tokens to the platform API (it does not stop delegated tokens, hence the role) |
| Pre-authorization and consent | platform API | Only the platform API may exchange users' tokens for `mcp.forward`, without a prompt |

Owners and assigned users are `operator_object_ids` from the zone values. A user who should reach MCP servers must be assigned to the platform API and hold `MCP.Use` on the mcp-gateway API. Assigning groups needs Entra ID P1.

## Deploy

```bash
# from infra/
./tf dev identity test
./tf dev identity plan
./tf dev identity apply
./tf dev identity output
```

`plan` saves the plan; `apply` applies only that saved plan.

## Checks

```bash
az ad app show --id api://aiplat-platform-api-dev --query "{scopes:api.oauth2PermissionScopes[].value, roles:appRoles[].value}" -o jsonc
az account get-access-token --scope api://aiplat-platform-api-dev/llm.invoke --query accessToken -o tsv \
  | cut -d. -f2 | python3 -c 'import sys,base64,json; p=sys.stdin.read().strip(); p+="="*(-len(p)%4); c=json.loads(base64.urlsafe_b64decode(p)); print({k:c.get(k) for k in ("aud","scp","ver")})'
```

| Symptom | Cause |
|---|---|
| `DuplicateValue` on create | The identifier URI is still held by a deleted app; delete it permanently under Entra > App registrations > Deleted applications |
| MCP 403 `not assigned to use MCP servers` | The user lacks `MCP.Use` on `aiplat-mcp-gateway-<env>` |
| `AADSTS65001` from the CLI | Pre-authorization has not propagated yet; wait a minute |
