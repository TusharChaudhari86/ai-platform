# Stage 10: private access

**Status:** not used in DEV.

DEV connects Key Vault, Event Hubs, evidence storage and Azure OpenAI to the VNet with **service endpoints** instead of private endpoints, because they are free (private endpoints would cost about USD 31 a month: four endpoints at USD 0.01 an hour plus four private DNS zones). That work lives in the stages that own each resource:

| Stage | Change |
|---|---|
| [02-network](../02-network) | Service endpoints on the subnets: AKS subnets for Key Vault, Event Hubs, Storage; APIM subnet for Event Hubs and Cognitive Services |
| [05-key-vault](../05-key-vault) | `key_vault_allowed_subnets`: AKS subnets |
| [06-audit](../06-audit) | `event_hubs_allowed_subnets`: AKS and APIM subnets; `evidence_allowed_subnets`: AKS subnets |
| [07-models](../07-models) | `openai_allowed_subnets`: APIM subnet |

With service endpoints each resource keeps a public address, but its firewall admits only the listed subnets (and your IP where a stage allows it), and traffic from those subnets stays on the Azure backbone.

## For production

Production should use private endpoints so public access can be fully off. This folder is where they go: one private endpoint per resource in `snet-private-endpoints`, private DNS zones `privatelink.vaultcore.azure.net`, `privatelink.servicebus.windows.net`, `privatelink.blob.core.windows.net`, `privatelink.openai.azure.com` (and `privatelink.azurecr.io` with a Premium registry), linked to the VNet. The resource stages then set their allowed IP and subnet lists to empty.
