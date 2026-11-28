output "namespace_id" {
  description = "Event Hubs namespace ID."
  value       = azurerm_eventhub_namespace.audit.id
}

output "namespace_fqdn" {
  description = "Namespace host name for producers and the APIM logger."
  value       = "${azurerm_eventhub_namespace.audit.name}.servicebus.windows.net"
}

output "hub_ids" {
  description = "Hub IDs keyed by hub name."
  value       = { for name, hub in azurerm_eventhub.this : name => hub.id }
}

output "storage_account_id" {
  description = "Audit storage account ID."
  value       = azurerm_storage_account.audit.id
}

output "container_ids" {
  description = "Container IDs: outbox and evidence."
  value       = { for key, container in azurerm_storage_container.this : key => container.id }
}
