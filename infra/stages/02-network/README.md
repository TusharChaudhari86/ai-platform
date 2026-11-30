# Stage 2: network

Creates DEV's VNet and subnets in the environment group. Nothing is attached to them yet: APIM arrives in stage 8, AKS in stage 9, private endpoints in stage 10.

| Resource | Name in DEV | Range | Notes |
|---|---|---|---|
| VNet | `vnet-aiplat-dev-eus` | `10.20.0.0/22` | In `rg-aiplat-dev-eus` |
| Subnet | `snet-aks-system` | `10.20.0.0/24` | AKS system pool nodes. Pods use CNI Overlay, so they take no VNet addresses |
| Subnet | `snet-aks-user` | `10.20.1.0/24` | AKS user pool nodes |
| Subnet | `snet-private-endpoints` | `10.20.2.0/24` | Private endpoints; NSG rules apply to them |
| Subnet | `snet-apim` | `10.20.3.0/24` | APIM (stage 8). Its NSG admits client HTTPS 443, APIM management 3443 and the load balancer probe 6390 |
| NSG | `nsg-aiplat-dev-eus-<subnet>` | — | One per subnet, Azure default rules only |
| Route table | `rt-aiplat-dev-eus` | — | Only when `firewall_private_ip` is set: sends AKS egress to the hub firewall |

Service endpoints (free) let the AKS subnets reach Key Vault, Event Hubs and Storage, and the APIM subnet reach Event Hubs and Azure OpenAI, over the Azure backbone. Stages 5, 6 and 7 admit these subnets in each resource's firewall. DEV uses them instead of private endpoints (about USD 31 a month).

Subnets have default outbound access turned off. Without a firewall, AKS gets egress from its own load balancer (stage 9 reads `aks_outbound_type`).

Not here: peering to a hub, DNS servers, flow logs (stage 15).

## Before you start

```bash
# once per subscription
az provider register --namespace Microsoft.Network
# wait for: Registered
az provider show -n Microsoft.Network --query registrationState -o tsv
```

Values are in `../../env/dev/02-network.tfvars`. Change `vnet_address_space` now if `10.20.0.0/22` could overlap a hub, on-premises or VPN range later; changing it after AKS exists means rebuilding the cluster.

## Test without Azure

```bash
terraform init -backend=false
# 10 passed, mocked provider
terraform test
```

## Plan and inspect

```bash
terraform init -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/02-network.tfstate"
terraform plan -var-file=../../env/dev/common.tfvars -var-file=../../env/dev/02-network.tfvars -out=tfplan
```

```bash
terraform show tfplan
terraform show -json tfplan | jq -r '.resource_changes[] | "\(.change.actions|join(",")) \(.address)"'
terraform show -json tfplan | jq '.resource_changes[] | select(.type=="azurerm_subnet") | .change.after | {name, address_prefixes, default_outbound_access_enabled, private_endpoint_network_policies}'
```

Expect 16 to create on a new environment: the VNet, four subnets, four NSGs, four NSG associations, three APIM NSG rules. With a firewall IP set, also a route table and two associations.

## Apply

```bash
terraform apply tfplan
terraform output
```

## Check in Azure

```bash
RG=rg-aiplat-dev-eus
VNET=vnet-aiplat-dev-eus

# VNet range
az network vnet show -g $RG -n $VNET --query "{name:name, space:addressSpace.addressPrefixes}" -o jsonc

# Subnets, their NSG, route table and egress setting
az network vnet subnet list -g $RG --vnet-name $VNET --query "[].{name:name, prefix:addressPrefix, nsg:networkSecurityGroup.id, routeTable:routeTable.id, defaultOutbound:defaultOutboundAccess, peNetworkPolicies:privateEndpointNetworkPolicies}" -o jsonc

# NSGs have no custom rules yet
az network nsg list -g $RG --query "[].{name:name, customRules:length(securityRules)}" -o table

# State stored in Azure
az storage blob list --account-name "$(grep storage_account_name ../../env/dev/backend.hcl | cut -d'"' -f2)" -c tfstate --auth-mode login --query "[].name" -o tsv
```

## If something goes wrong

| Symptom | Cause |
|---|---|
| `MissingSubscriptionRegistration` for Microsoft.Network | Run the `az provider register` line above and wait for Registered |
| `ResourceGroupNotFound` on `rg-aiplat-dev-eus` | Stage 1 not applied, or different `common.tfvars` values |
| `403` on init | Your public IP changed; update `01-foundation.tfvars` and re-apply stage 1 |
| `NetcfgSubnetRangeOutsideVnet` or overlap errors | `vnet_address_space` changed after apply; subnets are derived from it |

## Reused for production

Production runs this folder with `env/prod/02-network.tfvars`: its own range and, typically, `firewall_private_ip` set to the hub firewall.
