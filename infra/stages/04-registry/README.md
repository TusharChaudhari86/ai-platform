# Stage 4: container registry

**Status:** planned. The code is written after stage 3 is applied and checked; names and settings below are the intended design and may change then.

Creates the zone's container registry for `mcp-gateway` and other platform images. Nothing pushes or pulls yet: AKS gets pull rights in stage 9, the private endpoint comes in stage 10.

| Resource | Name in DEV | Group | Notes |
|---|---|---|---|
| Container registry | `acraiplatnonprodtdc` | `rg-aiplat-nonprod-shared-eus` | Shared by DEV and later UAT. Premium |

## Settings

- Admin user off; pushes and pulls use Entra identities only.
- Anonymous pull off.
- Public network access off by default. DEV may allow your IP so you can push images from the laptop until a pipeline agent exists.
- Untagged manifests deleted after 7 days.
- Role assignments use Azure RBAC on the whole registry (`LegacyRegistryPermissions` mode).

## Depends on

Stage 1 (shared group). Provider `Microsoft.ContainerRegistry` registered.

## Decide at this stage

| Input | Default |
|---|---|
| Tier | Premium (about USD 50 a month): needed for private endpoints and retention. Standard (about USD 20) means the registry stays public and stage 10 skips it |
| Allow your IP for pushes | Yes in DEV |
