output "table_ids" {
  description = "Custom table IDs by key."
  value       = { for key, t in azurerm_log_analytics_workspace_table_custom_log.this : key => t.id }
}

output "functions" {
  description = "KQL function aliases dashboards query (logging plan L10)."
  value       = sort(keys(local.functions))
}

output "workbook_id" {
  description = "Usage workbook resource ID, or null."
  value       = try(azurerm_application_insights_workbook.usage[0].id, null)
}
