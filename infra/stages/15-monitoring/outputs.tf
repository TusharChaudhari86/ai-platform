output "diagnostics" {
  description = "Resources that send logs to the workspace, and which categories."
  value       = local.diagnostics
}

output "alerts" {
  description = "Alert names."
  value       = [for a in azurerm_monitor_metric_alert.this : a.name]
}
