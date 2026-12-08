# Stack: identity (environment)

The environment's Entra objects: the access groups (RES), the platform API callers get front tokens for, and the mcp-gateway API APIM gets server tokens for. Tenant-wide, in no resource group; needs the Application Administrator role or higher. It reads nothing from Azure, so it can be applied while AKS is stopped.

| Object | Name in DEV | Notes |
|---|---|---|
| Security groups | `RES-AIPLAT-DEV-LLM`, `-MCP`, `-SSO` | Access groups (plan D24), one per key in `environments/dev/access.tfvars`; the description lists what each grants. Members come from the access request process, never from Terraform |
| App registration | `aiplat-platform-api-dev` | Platform API, `api://aiplat-platform-api-dev`, v2 tokens, access groups in the `groups` claim |
| Delegated scopes | `llm.invoke`, `mcp.invoke` | User tokens carry them in `scp` (plan D15) |
| App roles | `LLM.Invoke.<model>`, `MCP.Invoke.<server>` | One per entry in `platform_resources` (`access.tfvars`, plan D25); app tokens carry them in `roles`. `LLM.Invoke.All` and `MCP.Invoke.All` (plan 5.2) stay disabled until a later release removes them |
| Service principal | `aiplat-platform-api-dev` | Assignment required; operators and all access groups are assigned (the assignment is what puts a group in the `groups` claim) |
| App registration | `aiplat-vdi-client-dev` | Public client for developer tools, admin consent for both scopes |
| Pre-authorization | Azure CLI | DEV only (`preauthorize_azure_cli = true`) |
| App registration | `aiplat-mcp-gateway-dev` | mcp-gateway API, `api://aiplat-mcp-gateway-dev`, v2 tokens, access groups in the `groups` claim. Scope `mcp.forward` (admin only), app role `MCP.Forward.All` (apps) |
| Service principal | `aiplat-mcp-gateway-dev` | Access groups granting MCP servers or models are assigned (so they appear in users' server tokens, which mcp-gateway checks on both paths, plan D26); the platform API holds `MCP.Forward.All`. Assignment required, which limits app-only tokens to the platform API |
| Pre-authorization and consent | platform API | Only the platform API may exchange users' tokens for `mcp.forward`, without a prompt |

A `check` fails the plan if an access group grants a model or MCP server missing from `platform_resources`.

Owners are `operator_object_ids` from the zone values. "Assignment required" does not stop Entra issuing delegated (user) tokens for an API (tested in DEV, Free tier), so what a user may call is decided by the access groups in the token, checked by APIM and mcp-gateway. Group assignment and `ApplicationGroup` claims work on the Free tier (tested).

## Grant and revoke access (stand-in for SailPoint)

In production the access request process adds an approved user to the access group. In DEV, `grant_access.py` does the same Graph call. It reads the groups from this stack's `res_groups` output and signs in with your Azure CLI login. It needs [uv](https://docs.astral.sh/uv/), which installs `azure-identity` on first run.

Every change is also logged (logging plan L7): an access-change event with your object ID and `--reason` goes to `evh-llm-requests` (you have Data Sender on it) and appears in `AiplatAccessChanges()`. If the hub cannot be reached, the event waits in `.access-events.spool` and is sent on the next run.

```bash
# from infra/; omit the arguments to be asked for each value
stacks/env/identity/grant_access.py dev jdoe@your-organisation LLM,MCP --reason REQ-1234
stacks/env/identity/grant_access.py dev jdoe@your-organisation SSO --reason REQ-1235
stacks/env/identity/grant_access.py dev jdoe@your-organisation MCP --remove --reason REQ-1236
# unit tests
uv run --with pytest --with azure-identity pytest stacks/env/identity/tests
```

Access takes effect with the user's next token; a token already issued keeps its groups until it expires (about 1 hour).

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
| 403 `You have no access to ...` | The user is not in an access group that grants it, or their token predates the change |
| `grant_access.py`: `Insufficient privileges` | You neither own the group nor hold a role that may change membership |
| `AADSTS65001` from the CLI | Pre-authorization has not propagated yet; wait a minute |
