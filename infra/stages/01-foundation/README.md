# Stage 1: foundation

Creates the two resource groups (plan D16) and the storage account that holds Terraform state for every later stage.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Resource group | `rg-aiplat-dev-eus` | — | DEV's own resources: network, AKS, Key Vault, Event Hubs, evidence storage, Azure OpenAI |
| Resource group | `rg-aiplat-nonprod-shared-eus` | — | Shared by DEV and later UAT: state, APIM, registry, Log Analytics |
| Storage account | `staiplatnonprodtf<org-code>` | shared | Entra only (no keys, no SAS), TLS 1.2, ZRS, versioning and 30-day soft delete, reachable only from your IP, `prevent_destroy` |
| Container | `tfstate` | — | One state file per stage: `dev/NN-<name>.tfstate` |
| Role assignment | — | — | You get Storage Blob Data Contributor on the container only |

This stage starts with **local** state, because the account that will hold state does not exist yet. After the first apply it moves its own state into that account.

## Before you start

```bash
az login --tenant <tenant-guid>
az account set --subscription <nonprod-subscription-guid>
az provider register --namespace Microsoft.Storage      # once per subscription
curl -s https://ifconfig.me                             # your public IP
```

Fill the `<placeholders>` in `../../env/dev/common.tfvars` and `../../env/dev/01-foundation.tfvars`.

## Test without Azure

```bash
terraform init -backend=false
terraform test            # 7 passed, mocked provider
```

## Plan and inspect

```bash
terraform init
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/01-foundation.tfvars -out=tfplan
```

Read the saved plan before applying it:

```bash
terraform show tfplan                                            # full plan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.address=="azurerm_storage_account.state") | .change.after | {shared_access_key_enabled, public_network_access, min_tls_version, infrastructure_encryption_enabled, network_rules, blob_properties}'
```

Expect 5 to create: two resource groups, the storage account, the `tfstate` container, your role assignment. Values such as IDs show as `(known after apply)`.

## Apply

```bash
terraform apply tfplan
terraform output
```

If you changed a tfvars file after planning, plan again first; `apply tfplan` refuses a stale plan.

## Check in Azure

```bash
SA=$(terraform output -json backend | jq -r .storage_account_name)
RG=$(terraform output -json backend | jq -r .resource_group_name)

# Both resource groups and their tags
az group list --query "[?starts_with(name,'rg-aiplat')].{name:name, location:location, tags:tags}" -o jsonc

# State account: no keys, only your IP, TLS 1.2
az storage account show -n "$SA" -g "$RG" --query "{sharedKey:allowSharedKeyAccess, publicAccess:publicNetworkAccess, defaultAction:networkRuleSet.defaultAction, allowedIps:networkRuleSet.ipRules[].ipAddressOrRange, tls:minimumTlsVersion, sku:sku.name}" -o jsonc

# Versioning and soft delete
az storage account blob-service-properties show --account-name "$SA" -g "$RG" --query "{versioning:isVersioningEnabled, blobDelete:deleteRetentionPolicy, containerDelete:containerDeleteRetentionPolicy}" -o jsonc

# Your role on the container
az role assignment list --all --assignee "$(az ad signed-in-user show --query id -o tsv)" --query "[?contains(scope,'$SA')].{role:roleDefinitionName, scope:scope}" -o table

# Entra sign-in and IP rule work: lists the container (empty until the migration below)
az storage blob list --account-name "$SA" -c tfstate --auth-mode login -o table
```

The last command can return `AuthorizationPermissionMismatch` for a minute or two after the apply, until the role assignment takes effect.

## Move this stage's state into the account

1. Check that `../../env/dev/backend.hcl` matches `terraform output backend` (already filled for DEV).
2. Enable the backend and migrate. In this repo `backend.tf` is already committed, so for a new environment only the `init` is needed:

```bash
cp backend.tf.example backend.tf     # first time only
terraform init -migrate-state \
  -backend-config=../../env/dev/backend.hcl \
  -backend-config="key=dev/01-foundation.tfstate"
```

Answer `yes`. Then confirm and clean up:

```bash
az storage blob list --account-name "$SA" -c tfstate --auth-mode login --query "[].name" -o tsv   # dev/01-foundation.tfstate
rm -f terraform.tfstate terraform.tfstate.backup tfplan
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/01-foundation.tfvars  # must say: No changes
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `403 AuthorizationFailure` during migration | Role assignment not effective yet; wait a minute or two |
| `403 AuthorizationFailure` on any stage's `init` or `plan` | Your public IP changed and the state account blocks it. Terraform cannot fix this itself because it needs the state first. Add the new IP with `az storage account network-rule add -g rg-aiplat-nonprod-shared-eus --account-name staiplatnonprodtftdc --ip-address "$(curl -s -4 https://ifconfig.me)"`, put it in `01-foundation.tfvars` (and the other tfvars that list your IP), then re-apply this stage to remove the old one |
| `MissingSubscriptionRegistration` | Run the `az provider register` line above |
| Storage account name taken | `unique_suffix` must be unique across Azure; choose another |

## Reused for production

Production runs this folder with `env/prod/*.tfvars` and gets `rg-aiplat-prod-eus`, `rg-aiplat-prod-shared-eus` and its own state account. No code change.
