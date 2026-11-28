output "vnet_id" {
  description = "Spoke VNet ID."
  value       = module.network.vnet_id
}

output "subnet_ids" {
  description = "Spoke subnet IDs."
  value       = module.network.subnet_ids
}

output "registry_id" {
  description = "Container registry ID."
  value       = local.registry_id
}

output "log_analytics_workspace_id" {
  description = "Workspace for diagnostics in this zone and region."
  value       = local.workspace_id
}

output "app_insights_connection_string" {
  description = "Application Insights connection string for platform services (Entra ingestion only)."
  value       = azurerm_application_insights.this.connection_string
  sensitive   = true
}
