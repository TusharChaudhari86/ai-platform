output "diagnostics" {
  description = "Resources that send logs, and which categories."
  value       = { for key, d in local.diagnostics : key => d.log_categories }
}

output "alert_names" {
  description = "Alert rule names."
  value       = [for alert in azurerm_monitor_metric_alert.this : alert.name]
}
