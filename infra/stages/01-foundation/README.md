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

## Apply

```bash
terraform init
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/01-foundation.tfvars -out=tfplan
terraform apply tfplan
terraform output backend
```

Check in the portal: two resource groups, one storage account in the shared group, its Networking page set to "selected networks" with your IP.

## Move this stage's state into the account

1. Copy the `backend` output values into `../../env/dev/backend.hcl`.
2. Wait a minute or two for the role assignment to take effect.
3. Enable the backend and migrate:

```bash
cp backend.tf.example backend.tf
terraform init -migrate-state \
  -backend-config=../../env/dev/backend.hcl \
  -backend-config="key=dev/01-foundation.tfstate"
```

Answer `yes`. Then delete the local `terraform.tfstate*` files and run the plan again: it must say **No changes**.

## If something goes wrong

| Symptom | Cause |
|---|---|
| `403 AuthorizationFailure` during migration | Role assignment not effective yet, or your public IP changed. Re-run stage 1 with the new IP |
| `MissingSubscriptionRegistration` | Run the `az provider register` line above |
| Storage account name taken | `unique_suffix` must be unique across Azure; choose another |

## Reused for production

Production runs this folder with `env/prod/*.tfvars` and gets `rg-aiplat-prod-eus`, `rg-aiplat-prod-shared-eus` and its own state account. No code change.
