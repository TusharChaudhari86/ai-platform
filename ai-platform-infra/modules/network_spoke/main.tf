resource "azurerm_virtual_network" "spoke" {
  name                = var.names.spoke_vnet
  location            = var.location
  resource_group_name = var.resource_group_name
  address_space       = var.network.address_space
  dns_servers         = var.network.dns_servers
  tags                = var.tags
}

# ARO subnets carry no NSG: the cluster manages its own unless the preconfigured
# NSG feature is used. The master subnet must allow private link services.
resource "azurerm_subnet" "aro_master" {
  name                                          = var.names.subnet_master
  resource_group_name                           = var.resource_group_name
  virtual_network_name                          = azurerm_virtual_network.spoke.name
  address_prefixes                              = [var.network.aro_master_subnet_cidr]
  default_outbound_access_enabled               = false
  private_link_service_network_policies_enabled = false

  service_endpoint {
    service = "Microsoft.ContainerRegistry"
  }
}

resource "azurerm_subnet" "aro_worker" {
  name                            = var.names.subnet_worker
  resource_group_name             = var.resource_group_name
  virtual_network_name            = azurerm_virtual_network.spoke.name
  address_prefixes                = [var.network.aro_worker_subnet_cidr]
  default_outbound_access_enabled = false

  service_endpoint {
    service = "Microsoft.ContainerRegistry"
  }
}

resource "azurerm_subnet" "private_endpoints" {
  name                              = var.names.subnet_private
  resource_group_name               = var.resource_group_name
  virtual_network_name              = azurerm_virtual_network.spoke.name
  address_prefixes                  = [var.network.private_endpoints_subnet_cidr]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = "Enabled"
}

# Private endpoints accept only HTTPS and AMQP from private address space.
resource "azurerm_network_security_group" "private_endpoints" {
  name                = "nsg-${var.names.spoke_vnet}-private-endpoints"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  security_rule {
    name                       = "allow-https-amqp-from-private"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = ["443", "5671", "5672"]
    source_address_prefix      = "VirtualNetwork"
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

resource "azurerm_subnet_network_security_group_association" "private_endpoints" {
  subnet_id                 = azurerm_subnet.private_endpoints.id
  network_security_group_id = azurerm_network_security_group.private_endpoints.id
}

# Cluster egress goes to the firewall; learned routes must not bypass it.
resource "azurerm_route_table" "aro" {
  name                          = var.names.aro_route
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

resource "azurerm_subnet_route_table_association" "aro" {
  for_each = {
    master = azurerm_subnet.aro_master.id
    worker = azurerm_subnet.aro_worker.id
  }

  subnet_id      = each.value
  route_table_id = azurerm_route_table.aro.id
}

# Spoke side only; the network team creates the hub side.
resource "azurerm_virtual_network_peering" "to_hub" {
  count = var.network.hub_vnet_id == null ? 0 : 1

  name                      = "peer-${var.names.spoke_vnet}-to-hub"
  resource_group_name       = var.resource_group_name
  virtual_network_name      = azurerm_virtual_network.spoke.name
  remote_virtual_network_id = var.network.hub_vnet_id
  allow_forwarded_traffic   = true
  use_remote_gateways       = var.network.use_remote_gateways
}
