output "log_analytics" {
  description = "Workspace name and ID."
  value       = { name = module.log_analytics.name, id = module.log_analytics.id }
}

output "container_registry" {
  description = "Registry name and login server."
  value       = { name = module.container_registry.name, login_server = module.container_registry.login_server }
}

output "diagnostics" {
  description = "Resources of this stack that send logs, and which categories."
  value       = module.monitoring.diagnostics
}

output "log_functions" {
  description = "KQL functions dashboards query (logging plan L10)."
  value       = module.log_tables.functions
}

output "log_workbook_id" {
  description = "AI platform usage workbook."
  value       = module.log_tables.workbook_id
}
