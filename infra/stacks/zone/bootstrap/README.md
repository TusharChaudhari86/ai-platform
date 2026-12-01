# Stack: bootstrap (zone)

The zone's shared resource group and the storage account that holds every stack's Terraform state. Applied once per zone, before anything else.

| Resource | Name in nonprod | Notes |
|---|---|---|
| Resource group | `rg-aiplat-shared-nonprod-eus` | Holds what the zone's environments share |
| Storage account | `staiplattfnonprodeus` | Entra only (no keys, no SAS), TLS 1.2, ZRS, versioning and 30-day soft delete, reachable only from `operator_ips`, `prevent_destroy` |
| Container | `tfstate` | One state file per stack: `<target>/<stack>.tfstate` |
| Role assignments | — | Each operator gets Storage Blob Data Contributor on the container only |

Values: `environments/<zone>/zone.tfvars` (`operator_object_ids`, `operator_ips`).

## First deploy of a zone

The account that will hold the state does not exist yet, so this stack starts with state on your machine and then moves it:

```bash
# from infra/
az provider register --namespace Microsoft.Storage
./tf nonprod bootstrap --local plan
./tf nonprod bootstrap --local apply
# wait a minute or two for the role assignment, then:
./tf nonprod bootstrap migrate-state
./tf nonprod bootstrap plan
```

The last plan must say **No changes**. From then on use the commands without `--local`.

## If your IP changes

Every stack returns `403 AuthorizationFailure`, because the state account admits only `operator_ips`. Run `scripts/update-my-ip.sh`, then apply the stacks it lists.

## Checks

```bash
az storage account show -n staiplattfnonprodeus -g rg-aiplat-shared-nonprod-eus --query "{sharedKey:allowSharedKeyAccess, defaultAction:networkRuleSet.defaultAction, allowedIps:networkRuleSet.ipRules[].ipAddressOrRange, tls:minimumTlsVersion}" -o jsonc
az storage blob list --account-name staiplattfnonprodeus -c tfstate --auth-mode login --query "[].name" -o tsv
```
