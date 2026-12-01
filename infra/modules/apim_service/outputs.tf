output "id" {
  description = "APIM resource ID."
  value       = azurerm_api_management.this.id
}

output "name" {
  description = "APIM name."
  value       = azurerm_api_management.this.name
}

output "gateway_url" {
  description = "APIM gateway URL."
  value       = azurerm_api_management.this.gateway_url
}

output "principal_id" {
  description = "Object ID of APIM's managed identity."
  value       = azurerm_api_management.this.identity[0].principal_id
}

output "token_exchange_identity" {
  description = "User-assigned identity APIM signs token exchanges with."
  value = {
    name         = azurerm_user_assigned_identity.token_exchange.name
    id           = azurerm_user_assigned_identity.token_exchange.id
    client_id    = azurerm_user_assigned_identity.token_exchange.client_id
    principal_id = azurerm_user_assigned_identity.token_exchange.principal_id
  }
}
