# Stage 11: Entra

Creates the Entra objects every caller authenticates against. Tenant-wide, in no resource group; names carry the environment. Uses the `azuread` provider; whoever applies needs Application Administrator or higher (you are Global Administrator).

| Object | Name in DEV | Notes |
|---|---|---|
| App registration | `aiplat-dev-platform-api` | Platform API. Identifier URI `api://aiplat-dev-platform-api`, client ID `00000000-5c4b-4000-8000-000000000011`. v2 tokens |
| Delegated scopes | `llm.invoke`, `mcp.invoke` | User tokens carry them in `scp` (plan D15) |
| App roles | `LLM.Invoke.All`, `MCP.Invoke.All` | App tokens carry them in `roles`. Entra rejects a role and a scope that differ only by case, hence `.All` |
| Service principal | `aiplat-dev-platform-api` | Assignment required: only assigned users and apps get a token |
| Assignment | you | Default access, so you can call the platform as a user |
| App registration | `aiplat-dev-vdi-client` | Developer tools on VDI. Public client (no secret), client ID `00000000-5c4b-4000-8000-000000000010` |
| Consent | VDI client → both scopes | Admin consent for all users, so nobody sees a prompt |
| Pre-authorization | Azure CLI → both scopes | **DEV only** (`preauthorize_azure_cli = true`): test with `az account get-access-token` |

Scope and role IDs are derived from their names (`uuidv5`), so re-creating the app keeps them.

## Test without Azure

```bash
terraform init -backend=false
# 8 passed, mocked provider
terraform test
```

## Plan and apply

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/11-entra.tfstate"
# must be dev/11-entra.tfstate
jq -r .backend.config.key .terraform/terraform.tfstate
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/11-entra.tfvars -out=tfplan
terraform apply tfplan
terraform output
```

Expect 7 to create.

## Check in Entra

```bash
# Scopes and roles
az ad app show --id api://aiplat-dev-platform-api --query "{scopes:api.oauth2PermissionScopes[].value, roles:appRoles[].value, tokenVersion:api.requestedAccessTokenVersion}" -o jsonc

# Assignment required, and who is assigned
SP=$(az ad sp list --display-name aiplat-dev-platform-api --query "[0].id" -o tsv)
az ad sp show --id $SP --query appRoleAssignmentRequired -o tsv
az rest --method get --url "https://graph.microsoft.com/v1.0/servicePrincipals/$SP/appRoleAssignedTo" --query "value[].principalDisplayName" -o tsv

# A user token for the platform, decoded without printing it
az account get-access-token --scope api://aiplat-dev-platform-api/llm.invoke --query accessToken -o tsv \
  | cut -d. -f2 | python3 -c 'import sys,base64,json; p=sys.stdin.read().strip(); p+="="*(-len(p)%4); c=json.loads(base64.urlsafe_b64decode(p)); print({k:c.get(k) for k in ("aud","scp","ver","azp")})'
```

`aud` is the platform API client ID and `scp` is `llm.invoke mcp.invoke`.

## If something goes wrong

| Symptom | Cause |
|---|---|
| `DuplicateValue` on create | A scope and an app role share a value in any case, or the identifier URI is in use |
| `Insufficient privileges` | You need Application Administrator, Cloud Application Administrator or Global Administrator |
| `AADSTS65001` consent required from the CLI | `preauthorize_azure_cli` is false, or the pre-authorization has not propagated yet (wait a minute) |
| `AADSTS501051` not assigned | Assignment is required; assign the user or app to the platform API |

## Reused for production

Production runs this folder with `env/prod/11-entra.tfvars`: `aiplat-prod-platform-api`, `preauthorize_azure_cli = false`, users assigned through groups.
