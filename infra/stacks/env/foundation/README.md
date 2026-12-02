# Stack: foundation (environment)

The environment's resource group, network and Application Insights.

| Resource | Name in DEV | Notes |
|---|---|---|
| Resource group | `rg-aiplat-dev-eus` | Everything the environment owns |
| VNet | `vnet-aiplat-dev-eus` | `10.20.0.0/22`, four /24 quarters, one per possible subnet; only the subnets in `subnets` (`environments/<env>/network.tfvars`) are created |
| Subnet | `snet-aks-system` `10.20.0.0/24` | AKS system pool. Service endpoints: Key Vault, Event Hubs, Storage, Azure OpenAI (mcp-gateway, plan D26) |
| Subnet | `snet-aks-user` `10.20.1.0/24` | AKS user pool, same service endpoints. **Not in DEV** (no user pool) |
| Subnet | `snet-private-endpoints` `10.20.2.0/24` | For private endpoints (production). **Not in DEV** (service endpoints instead) |
| Subnet | `snet-apim` `10.20.3.0/24` | APIM. Service endpoints: Event Hubs, Azure OpenAI |
| NSGs | `nsg-aiplat-<subnet>-dev-eus` | One per created subnet (DEV: AKS system and APIM), default rules; APIM's also admits 443 (clients), 3443 (APIM management), 6390 (load balancer) |
| Application Insights | `appi-aiplat-dev-eus` | Stored in the zone workspace, 30 days, Entra-only ingestion |

Subnets have no default outbound access. Service endpoints (free) replace private endpoints in DEV; each service's firewall admits the subnets in the `data` stack. With `firewall_private_ip` set, a route table `rt-aiplat-dev-eus` sends AKS egress to the firewall and the `aks` stack must use `userDefinedRouting`.

Needs: `shared` (the workspace). Provider registered: `Microsoft.Network`.

Values: `environments/<env>/foundation.tfvars`. Changing `vnet_address_space` after AKS exists means rebuilding the cluster.

## Deploy

```bash
# from infra/
./tf dev foundation test
./tf dev foundation plan
./tf dev foundation apply
./tf dev foundation output
```

`plan` saves the plan; `apply` applies only that saved plan.

## Checks

```bash
az network vnet subnet list -g rg-aiplat-dev-eus --vnet-name vnet-aiplat-dev-eus --query "[].{name:name, prefix:addressPrefix, endpoints:serviceEndpoints[].service, defaultOutbound:defaultOutboundAccess}" -o jsonc
az network nsg rule list -g rg-aiplat-dev-eus --nsg-name nsg-aiplat-apim-dev-eus --query "[].{name:name, port:destinationPortRange, source:sourceAddressPrefix}" -o table
```

Azure creates an "Application Insights Smart Detection" action group in the resource group on its own; delete it before destroying this stack, or the group deletion is refused.
