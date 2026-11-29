output "vnet_id" {
  description = "Spoke VNet ID."
  value       = azurerm_virtual_network.spoke.id
}

output "subnet_ids" {
  description = "Subnet IDs: aks_system, aks_user, private_endpoints."
  value = {
    aks_system        = azurerm_subnet.aks_system.id
    aks_user          = azurerm_subnet.aks_user.id
    private_endpoints = azurerm_subnet.private_endpoints.id
  }
}

output "route_table_id" {
  description = "Route table on the AKS node subnets (outbound type userDefinedRouting)."
  value       = azurerm_route_table.aks.id
}
