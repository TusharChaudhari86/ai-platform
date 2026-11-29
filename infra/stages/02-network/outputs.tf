output "vnet" {
  description = "VNet name and ID."
  value       = { name = azurerm_virtual_network.this.name, id = azurerm_virtual_network.this.id }
}

output "subnets" {
  description = "Subnet name and range, by key."
  value       = { for key, subnet in azurerm_subnet.this : key => { name = subnet.name, address_prefix = subnet.address_prefixes[0] } }
}

output "aks_outbound_type" {
  description = "What stage 9 sets as the AKS outbound type."
  value       = local.use_firewall ? "userDefinedRouting" : "loadBalancer"
}
