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
