module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  tags  = merge(var.tags, { env = var.environment })

  # Four equal subnets of the VNet range.
  subnet_index = {
    aks_system        = 0
    aks_user          = 1
    private_endpoints = 2
    apim              = 3
  }

  # Inbound rules APIM needs when placed in a VNet in External mode. Outbound
  # needs (Storage, SQL, Key Vault, Azure Monitor) are covered by the default
  # AllowInternetOutBound rule.
  apim_inbound_rules = {
    client-https  = { priority = 100, port = "443", source = "Internet" }
    management    = { priority = 110, port = "3443", source = "ApiManagement" }
    load-balancer = { priority = 120, port = "6390", source = "AzureLoadBalancer" }
  }

  # Service endpoints: traffic from these subnets to the listed services stays
  # on the Azure backbone, and each service's firewall can admit the subnet
  # (stages 5, 6, 7). Free, unlike private endpoints.
  # AKS (mcp-gateway): Key Vault secrets, Event Hubs audit, outbox storage.
  # APIM: Event Hubs logger, Azure OpenAI.
  service_endpoints = {
    aks_system        = ["Microsoft.KeyVault", "Microsoft.EventHub", "Microsoft.Storage"]
    aks_user          = ["Microsoft.KeyVault", "Microsoft.EventHub", "Microsoft.Storage"]
    private_endpoints = []
    apim              = ["Microsoft.EventHub", "Microsoft.CognitiveServices"]
  }

  aks_subnets  = toset(["aks_system", "aks_user"])
  use_firewall = var.firewall_private_ip != null
}

# Created by stage 1; looked up by name (plan D17). Fails here if stage 1 is missing.
data "azurerm_resource_group" "env" {
  name = local.names.rg_env
}

resource "azurerm_virtual_network" "this" {
  name                = local.names.vnet
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  address_space       = [var.vnet_address_space]
  tags                = local.tags
}

resource "azurerm_subnet" "this" {
  for_each = local.subnet_index

  name                 = local.names.subnets[each.key]
  resource_group_name  = data.azurerm_resource_group.env.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 2, each.value)]

  # No implicit internet egress; AKS gets egress from its load balancer or the firewall.
  default_outbound_access_enabled = false

  # Let NSG and route table rules apply to private endpoints too.
  private_endpoint_network_policies = each.key == "private_endpoints" ? "Enabled" : "Disabled"

  dynamic "service_endpoint" {
    for_each = toset(local.service_endpoints[each.key])

    content {
      service = service_endpoint.value
    }
  }
}

# One NSG per subnet with Azure's default rules only: VNet and load balancer
# traffic in, everything else from outside denied. Later stages add rules.
resource "azurerm_network_security_group" "this" {
  for_each = local.subnet_index

  name                = local.names.nsgs[each.key]
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  tags                = local.tags
}

resource "azurerm_network_security_rule" "apim_inbound" {
  for_each = local.apim_inbound_rules

  name                        = "allow-${each.key}"
  resource_group_name         = data.azurerm_resource_group.env.name
  network_security_group_name = azurerm_network_security_group.this["apim"].name
  priority                    = each.value.priority
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = each.value.port
  source_address_prefix       = each.value.source
  destination_address_prefix  = "VirtualNetwork"
}

resource "azurerm_subnet_network_security_group_association" "this" {
  for_each = local.subnet_index

  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.this[each.key].id
}

# --- Optional: send AKS egress through a hub firewall ---------------------------

resource "azurerm_route_table" "egress" {
  count = local.use_firewall ? 1 : 0

  name                          = local.names.route_table
  resource_group_name           = data.azurerm_resource_group.env.name
  location                      = var.location
  bgp_route_propagation_enabled = false
  tags                          = local.tags

  route {
    name                   = "default-to-firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.firewall_private_ip
  }
}

resource "azurerm_subnet_route_table_association" "egress" {
  for_each = local.use_firewall ? local.aks_subnets : toset([])

  subnet_id      = azurerm_subnet.this[each.key].id
  route_table_id = azurerm_route_table.egress[0].id
}
