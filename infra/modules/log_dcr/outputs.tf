output "id" {
  description = "Data collection rule resource ID (scope for Monitoring Metrics Publisher)."
  value       = azurerm_monitor_data_collection_rule.this.id
}

output "immutable_id" {
  description = "The rule's immutable ID, which the Logs Ingestion API addresses."
  value       = azurerm_monitor_data_collection_rule.this.immutable_id
}

output "logs_ingestion_endpoint" {
  description = "The rule's own ingestion endpoint (Direct kind)."
  value       = azurerm_monitor_data_collection_rule.this.logs_ingestion_endpoint
}

output "streams" {
  description = "Input stream name by table key."
  value       = { for key, t in var.tables : key => t.stream }
}
