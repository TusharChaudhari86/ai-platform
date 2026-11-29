# Stage 10: private access

**Status:** planned. The code is written after stage 9 is applied and checked; names and settings below are the intended design and may change then.

Connects the phase B resources to the VNet: private endpoints in `snet-private-endpoints` and the private DNS zones that resolve them.

| Resource | Private DNS zone | Endpoint for |
|---|---|---|
| Key Vault | `privatelink.vaultcore.azure.net` | Stage 5 |
| Event Hubs | `privatelink.servicebus.windows.net` | Stage 6 |
| Evidence storage | `privatelink.blob.core.windows.net` | Stage 6 |
| Azure OpenAI | `privatelink.openai.azure.com` | Stage 7 |
| Container registry | `privatelink.azurecr.io` | Stage 4, only if Premium; skipped in DEV (Standard) |
| Azure Monitor (optional) | Private link scope zones | Stage 3, lets DEV turn public ingestion off |

## Settings

- DNS zones linked to the DEV VNet. With no hub in DEV they live in the shared group, so UAT can link to them later.
- After this stage, resources with public access off are reachable only from the VNet.

## Depends on

Stages 2 and 4 to 7.

## Decide at this stage

| Input | Notes |
|---|---|
| Where DNS zones live | Shared group in DEV; usually the hub in production |
| Laptop access afterwards | Keep your IP allowed on Key Vault and the registry in DEV, or add a VPN or jump host |
