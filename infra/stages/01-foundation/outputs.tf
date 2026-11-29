output "resource_groups" {
  description = "Environment and shared resource group names."
  value = {
    env    = azurerm_resource_group.env.name
    shared = azurerm_resource_group.shared.name
  }
}

output "backend" {
  description = "Values for env/<env>/backend.hcl."
  value = {
    resource_group_name  = azurerm_resource_group.shared.name
    storage_account_name = azurerm_storage_account.state.name
    container_name       = azurerm_storage_container.state.name
  }
}
