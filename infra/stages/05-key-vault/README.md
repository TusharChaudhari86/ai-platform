# Stage 5: Key Vault

Creates DEV's Key Vault. It will hold the credentials `mcp-gateway` uses to call upstream MCP servers (plan D8). Terraform writes no secrets.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Key Vault | `kv-aiplat-dev-eus-tdc` | `rg-aiplat-dev-eus` | Standard, the cheapest tier; billed per operation, nothing while idle |
| Role assignment | — | — | You get Key Vault Secrets Officer (add, read, delete secrets) |

## Settings

- Azure roles only, no access policies. `mcp-gateway` gets read-only Secrets User in stage 12.
- Firewall denies everything except `key_vault_allowed_ips` (your IP in DEV) and `key_vault_allowed_subnets` (the AKS subnets, through their Key Vault service endpoint from stage 2). With both empty, public access is off entirely.
- Not usable by VMs, disk encryption or ARM templates.
- DEV: 7-day recovery and **purge protection off**, so `terraform destroy` frees the name at once. The code defaults to 90 days and purge protection on, for production. Purge protection cannot be turned off once on.

## Before you start

```bash
az provider register --namespace Microsoft.KeyVault
# wait for: Registered
az provider show -n Microsoft.KeyVault --query registrationState -o tsv
```

Values are in `../../env/dev/05-key-vault.tfvars`. Your IP is there and in `01-foundation.tfvars`; update both when it changes.

## Test without Azure

```bash
terraform init -backend=false
# 9 passed, mocked provider
terraform test
```

## Plan and inspect

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/05-key-vault.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/05-key-vault.tfvars -out=tfplan
```

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_key_vault") | .change.after | {name, sku_name, rbac_authorization_enabled, purge_protection_enabled, soft_delete_retention_days, public_network_access_enabled, network_acls}'
```

Expect 2 to create: the vault and your Secrets Officer role.

## Apply

```bash
terraform apply tfplan
terraform output
```

## Check in Azure

```bash
KV=kv-aiplat-dev-eus-tdc

# Settings
az keyvault show -n $KV --query "{sku:properties.sku.name, rbac:properties.enableRbacAuthorization, purgeProtection:properties.enablePurgeProtection, retentionDays:properties.softDeleteRetentionInDays, public:properties.publicNetworkAccess, defaultAction:properties.networkAcls.defaultAction, allowedIps:properties.networkAcls.ipRules[].value}" -o jsonc

# Your role
az role assignment list --scope "$(az keyvault show -n $KV --query id -o tsv)" --query "[].{role:roleDefinitionName, who:principalName}" -o table

# Write, read and delete a test secret (role can take a minute or two to apply)
az keyvault secret set --vault-name $KV -n smoke-test --value hello -o none
az keyvault secret show --vault-name $KV -n smoke-test --query value -o tsv
az keyvault secret delete --vault-name $KV -n smoke-test -o none
az keyvault secret purge --vault-name $KV -n smoke-test
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `MissingSubscriptionRegistration` | Run the `az provider register` line above |
| `ForbiddenByConnection` or `Client address is not authorized` | Your IP changed; update `05-key-vault.tfvars` and re-apply |
| `ForbiddenByRbac` right after apply | The role assignment is not effective yet; wait a minute or two |
| `VaultAlreadyExists` or name in use after a destroy | A soft-deleted vault keeps its name; `az keyvault purge -n kv-aiplat-dev-eus-tdc` (works only with purge protection off) |

## Reused for production

Production runs this folder with `env/prod/05-key-vault.tfvars`: 90-day recovery, purge protection on, `key_vault_allowed_ips = []`.
