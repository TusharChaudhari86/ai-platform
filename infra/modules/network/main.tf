locals {
  # One entry per subnet and inbound rule, keyed "<subnet>/<rule>".
  inbound_rules = merge([
    for subnet_key, subnet in var.subnets : {
      for rule_key, rule in subnet.inbound_rules :
      "${subnet_key}/${rule_key}" => merge(rule, { subnet_key = subnet_key, name = rule_key })
    }
  ]...)

  routed_subnets = var.route_table == null ? toset([]) : toset(var.route_table.subnet_keys)
}

resource "azurerm_virtual_network" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  for_each = var.subnets

  name                 = each.value.name
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value.address_prefix]

  # No implicit internet egress; workloads get egress from a load balancer or firewall.
  default_outbound_access_enabled = false

  private_endpoint_network_policies = each.value.private_endpoint_network_policies

  dynamic "service_endpoint" {
    for_each = toset(each.value.service_endpoints)

    content {
      service = service_endpoint.value
    }
  }
}

# One NSG per subnet: Azure's default rules (VNet and load balancer traffic in,
# everything else from outside denied) plus the subnet's inbound_rules.
resource "azurerm_network_security_group" "this" {
  for_each = var.subnets

  name                = each.value.nsg_name
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_network_security_rule" "inbound" {
  for_each = local.inbound_rules

  name                        = "allow-${each.value.name}"
  resource_group_name         = var.resource_group_name
  network_security_group_name = azurerm_network_security_group.this[each.value.subnet_key].name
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
  for_each = var.subnets

  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.this[each.key].id
}

# --- Optional: outbound through a firewall ---------------------------------------

resource "azurerm_route_table" "egress" {
  count = var.route_table == null ? 0 : 1

  name                          = var.route_table.name
  resource_group_name           = var.resource_group_name
  location                      = var.location
  bgp_route_propagation_enabled = false
  tags                          = var.tags

  route {
    name                   = "default-to-firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.route_table.firewall_private_ip
  }
}

resource "azurerm_subnet_route_table_association" "egress" {
  for_each = local.routed_subnets

  subnet_id      = azurerm_subnet.this[each.key].id
  route_table_id = azurerm_route_table.egress[0].id
}
