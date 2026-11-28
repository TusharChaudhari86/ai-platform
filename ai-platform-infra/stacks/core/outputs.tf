output "key_vault_uri" {
  description = "Key Vault URI; server owners seed secrets here."
  value       = module.key_vault.uri
}

output "eventhub_namespace_fqdn" {
  description = "Event Hubs namespace host for producers."
  value       = module.audit.namespace_fqdn
}

output "model_endpoint" {
  description = "Model endpoint; the gateway stack derives the APIM backend from it."
  value       = module.models.endpoint
}

output "audit_container_ids" {
  description = "Outbox and evidence container IDs."
  value       = module.audit.container_ids
}
