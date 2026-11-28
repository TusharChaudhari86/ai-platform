output "vnet_id" {
  description = "Operations VNet ID."
  value       = azurerm_virtual_network.ops.id
}

output "agents_subnet_id" {
  description = "Agent subnet ID."
  value       = azurerm_subnet.agents.id
}

output "state_private_endpoint_ip" {
  description = "Private IP of the state blob endpoint, for DNS checks."
  value       = azurerm_private_endpoint.state.private_service_connection[0].private_ip_address
}

output "pools" {
  description = "Agent pools with their scale set ID and Jenkins label."
  value = {
    for key, pool in azurerm_linux_virtual_machine_scale_set.pool : key => {
      id            = pool.id
      jenkins_label = pool.tags["jenkins-label"]
    }
  }
}
