output "vnet_id" {
  description = "Spoke VNet ID."
  value       = azurerm_virtual_network.spoke.id
}

output "subnet_ids" {
  description = "Subnet IDs: aro_master, aro_worker, private_endpoints."
  value = {
    aro_master        = azurerm_subnet.aro_master.id
    aro_worker        = azurerm_subnet.aro_worker.id
    private_endpoints = azurerm_subnet.private_endpoints.id
  }
}

output "route_table_id" {
  description = "Route table on the ARO subnets."
  value       = azurerm_route_table.aro.id
}
