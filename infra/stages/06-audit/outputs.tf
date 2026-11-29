output "event_hubs" {
  description = "Namespace name and ID, and hub names."
  value = {
    namespace = azurerm_eventhub_namespace.this.name
    id        = azurerm_eventhub_namespace.this.id
    hubs      = [for hub in azurerm_eventhub.this : hub.name]
  }
}

output "evidence_storage" {
  description = "Evidence storage account name and ID, and its containers."
  value = {
    name       = azurerm_storage_account.evidence.name
    id         = azurerm_storage_account.evidence.id
    containers = [azurerm_storage_container.outbox.name, azurerm_storage_container.evidence.name]
  }
}
