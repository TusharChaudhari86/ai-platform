# Stage 4: container registry

Creates the zone's container registry for `mcp-gateway` and other platform images. AKS gets pull rights in stage 9; the private endpoint comes in stage 10.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Container registry | `acraiplatnonprodtdc` | `rg-aiplat-nonprod-shared-eus` | Shared by DEV and later UAT. Standard in DEV |
| Role assignment | — | — | You get AcrPush (push and pull) on the registry |

## Settings

- No admin user, no anonymous pull: Entra identities only.
- Rights are Azure roles on the whole registry (`LegacyRegistryPermissions`).
- **DEV uses Standard:** reachable from the internet (still Entra sign-in only), no IP rules, no private endpoint, no untagged-image retention.
- **With Premium** (production): public access denied except from `registry_allowed_ips`; an empty list turns public access off. Untagged manifests deleted after 7 days, zone redundant, private endpoint in stage 10. IP rules on Standard are rejected.

## Before you start

```bash
az provider register --namespace Microsoft.ContainerRegistry
az provider show -n Microsoft.ContainerRegistry --query registrationState -o tsv   # wait for: Registered
```

Values are in `../../env/dev/04-registry.tfvars`. Standard costs about USD 20 a month, Premium about USD 50.

## Test without Azure

```bash
terraform init -backend=false
terraform test            # 9 passed, mocked provider
```

## Plan and inspect

```bash
terraform init -reconfigure -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/04-registry.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/04-registry.tfvars -out=tfplan
```

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_container_registry") | .change.after | {name, sku, admin_enabled, anonymous_pull_enabled, public_network_access_enabled, network_rule_set, retention_policy_in_days, zone_redundancy_enabled, role_assignment_mode}'
```

Expect 2 to create: the registry and your AcrPush role.

## Apply

```bash
terraform apply tfplan
terraform output
```

## Check in Azure

```bash
ACR=acraiplatnonprodtdc

# Settings
az acr show -n $ACR --query "{sku:sku.name, admin:adminUserEnabled, anonymousPull:anonymousPullEnabled, public:publicNetworkAccess, defaultAction:networkRuleSet.defaultAction, allowedIps:networkRuleSet.ipRules[].ipAddressOrRange, retentionDays:policies.retentionPolicy.days, zoneRedundancy:zoneRedundancy}" -o jsonc

# Your role
az role assignment list --scope "$(az acr show -n $ACR --query id -o tsv)" --query "[].{role:roleDefinitionName, who:principalName}" -o table

# Sign in with Entra and push a test image (role can take a minute or two to apply)
az acr login -n $ACR
docker pull mcr.microsoft.com/hello-world
docker tag mcr.microsoft.com/hello-world $ACR.azurecr.io/hello-world:test
docker push $ACR.azurecr.io/hello-world:test
az acr repository list -n $ACR -o table

# Remove the test image
az acr repository delete -n $ACR --repository hello-world --yes
```

No Docker on the laptop? `az acr import -n $ACR --source mcr.microsoft.com/hello-world:latest --image hello-world:test` checks the same rights.

## If something goes wrong

| Symptom | Cause |
|---|---|
| `MissingSubscriptionRegistration` | Run the `az provider register` line above |
| `denied: client with IP ... is not allowed access` | Premium only: your IP is not in `registry_allowed_ips` |
| `unauthorized` on push right after apply | The role assignment is not effective yet; wait a minute or two |
| Name already taken | `unique_suffix` must be unique across Azure |

## Reused for production

Production runs this folder with `env/prod/04-registry.tfvars`: its own registry `acraiplatprodtdc`, Premium, `registry_allowed_ips = []` so it is reachable only through its private endpoint.
