output "log_analytics" {
  description = "Workspace name and ID."
  value       = { name = azurerm_log_analytics_workspace.this.name, id = azurerm_log_analytics_workspace.this.id }
}

output "app_insights" {
  description = "App Insights name and ID. Services read the connection string at deploy time, not from this output."
  value       = { name = azurerm_application_insights.this.name, id = azurerm_application_insights.this.id }
}
