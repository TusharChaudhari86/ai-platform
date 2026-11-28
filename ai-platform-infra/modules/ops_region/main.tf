locals {
  base_name = "${var.name_prefix}-${var.zone}-ops-${var.region_code}"
}

resource "azurerm_virtual_network" "ops" {
  name                = "vnet-${local.base_name}"
  location            = var.location
  resource_group_name = var.resource_group_name
  address_space       = var.network.address_space
  dns_servers         = var.network.dns_servers
  tags                = var.tags
}

resource "azurerm_subnet" "agents" {
  name                            = "snet-agents"
  resource_group_name             = var.resource_group_name
  virtual_network_name            = azurerm_virtual_network.ops.name
  address_prefixes                = [var.network.agents_subnet_cidr]
  default_outbound_access_enabled = false
}

resource "azurerm_subnet" "private_endpoints" {
  name                              = "snet-private-endpoints"
  resource_group_name               = var.resource_group_name
  virtual_network_name              = azurerm_virtual_network.ops.name
  address_prefixes                  = [var.network.private_endpoints_subnet_cidr]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = "Enabled"
}

# Agents connect out to the Jenkins controller; nothing connects in.
resource "azurerm_network_security_group" "agents" {
  name                = "nsg-${local.base_name}-agents"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  security_rule {
    name                       = "deny-all-inbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

# Only the agents and the named operator networks may reach the state endpoint.
resource "azurerm_network_security_group" "private_endpoints" {
  name                = "nsg-${local.base_name}-private-endpoints"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  security_rule {
    name                       = "allow-https-from-agents-and-operators"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefixes    = concat([var.network.agents_subnet_cidr], var.network.operator_cidrs)
    destination_address_prefix = var.network.private_endpoints_subnet_cidr
  }

  security_rule {
    name                       = "deny-all-inbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "agents" {
  subnet_id                 = azurerm_subnet.agents.id
  network_security_group_id = azurerm_network_security_group.agents.id
}

resource "azurerm_subnet_network_security_group_association" "private_endpoints" {
  subnet_id                 = azurerm_subnet.private_endpoints.id
  network_security_group_id = azurerm_network_security_group.private_endpoints.id
}

# All agent egress goes to the approved firewall; learned routes must not bypass it.
resource "azurerm_route_table" "agents" {
  name                          = "rt-${local.base_name}-agents"
  location                      = var.location
  resource_group_name           = var.resource_group_name
  bgp_route_propagation_enabled = false
  tags                          = var.tags

  route {
    name                   = "default-to-firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.network.egress_next_hop_ip
  }
}

resource "azurerm_subnet_route_table_association" "agents" {
  subnet_id      = azurerm_subnet.agents.id
  route_table_id = azurerm_route_table.agents.id
}

# Spoke side only. The hub side is created by the network team.
resource "azurerm_virtual_network_peering" "to_hub" {
  count = var.network.hub_vnet_id == null ? 0 : 1

  name                      = "peer-${local.base_name}-to-hub"
  resource_group_name       = var.resource_group_name
  virtual_network_name      = azurerm_virtual_network.ops.name
  remote_virtual_network_id = var.network.hub_vnet_id
  allow_forwarded_traffic   = true
  use_remote_gateways       = var.network.use_remote_gateways
}
