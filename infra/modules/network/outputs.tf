output "vnet_id" {
  description = "Virtual network ID."
  value       = azurerm_virtual_network.this.id
}

output "vnet_name" {
  description = "Virtual network name."
  value       = azurerm_virtual_network.this.name
}

output "subnet_ids" {
  description = "Subnet IDs by key."
  value       = { for key, subnet in azurerm_subnet.this : key => subnet.id }
}

output "subnet_prefixes" {
  description = "Subnet ranges by key."
  value       = { for key, subnet in azurerm_subnet.this : key => subnet.address_prefixes[0] }
}
