output "resource_group" {
  description = "Environment resource group name."
  value       = azurerm_resource_group.env.name
}

output "vnet" {
  description = "VNet name and ID."
  value       = { name = module.network.vnet_name, id = module.network.vnet_id }
}

output "subnets" {
  description = "Subnet ranges by key."
  value       = module.network.subnet_prefixes
}

output "aks_outbound_type" {
  description = "What the aks stack must set as outbound type."
  value       = var.firewall_private_ip == null ? "loadBalancer" : "userDefinedRouting"
}
