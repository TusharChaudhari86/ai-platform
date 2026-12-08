output "namespace_id" {
  description = "Event Hubs namespace ID."
  value       = azurerm_eventhub_namespace.this.id
}

output "namespace_name" {
  description = "Event Hubs namespace name."
  value       = azurerm_eventhub_namespace.this.name
}

output "event_hub_ids" {
  description = "Event hub IDs by key."
  value       = { for key, hub in azurerm_eventhub.this : key => hub.id }
}

output "storage_account_id" {
  description = "Evidence storage account ID."
  value       = azurerm_storage_account.evidence.id
}

output "storage_account_name" {
  description = "Evidence storage account name."
  value       = azurerm_storage_account.evidence.name
}

output "container_ids" {
  description = "Container IDs: outbox, evidence and the extra ones, by key."
  value = merge(
    { for key, c in azurerm_storage_container.extra : key => c.id },
    {
      outbox   = azurerm_storage_container.outbox.id
      evidence = azurerm_storage_container.evidence.id
    },
  )
}
