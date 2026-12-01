output "backend" {
  description = "Values for environments/<zone>/backend.hcl."
  value = {
    resource_group_name  = azurerm_resource_group.shared.name
    storage_account_name = azurerm_storage_account.state.name
    container_name       = azurerm_storage_container.state.name
  }
}
