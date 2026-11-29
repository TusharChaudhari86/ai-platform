output "registry" {
  description = "Registry name, ID and login server."
  value = {
    name         = azurerm_container_registry.this.name
    id           = azurerm_container_registry.this.id
    login_server = azurerm_container_registry.this.login_server
  }
}
