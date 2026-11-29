output "apim" {
  description = "APIM name, ID, gateway URL and identity."
  value = {
    name         = azurerm_api_management.this.name
    id           = azurerm_api_management.this.id
    gateway_url  = azurerm_api_management.this.gateway_url
    principal_id = azurerm_api_management.this.identity[0].principal_id
  }
}
