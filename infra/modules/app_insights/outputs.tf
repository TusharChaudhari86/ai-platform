output "id" {
  description = "App Insights resource ID."
  value       = azurerm_application_insights.this.id
}

output "name" {
  description = "App Insights name."
  value       = azurerm_application_insights.this.name
}
