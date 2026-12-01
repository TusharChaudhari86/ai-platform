output "id" {
  description = "Workspace resource ID."
  value       = azurerm_log_analytics_workspace.this.id
}

output "name" {
  description = "Workspace name."
  value       = azurerm_log_analytics_workspace.this.name
}

output "workspace_id" {
  description = "Workspace (customer) ID, used for queries."
  value       = azurerm_log_analytics_workspace.this.workspace_id
}
