output "key_vault" {
  description = "Key Vault name and URI."
  value       = { name = module.key_vault.name, uri = module.key_vault.uri }
}

output "event_hubs" {
  description = "Event Hubs namespace and hub names."
  value       = { namespace = module.audit.namespace_name, hubs = local.names.event_hubs }
}

output "evidence_storage" {
  description = "Evidence storage account name."
  value       = module.audit.storage_account_name
}

output "openai" {
  description = "Azure OpenAI account name, endpoint and deployments."
  value       = { name = module.openai.name, endpoint = module.openai.endpoint, deployments = module.openai.deployments }
}

output "diagnostics" {
  description = "Resources of this stack that send logs, and which categories."
  value       = module.monitoring.diagnostics
}

output "alerts" {
  description = "Alert rule names."
  value       = module.monitoring.alert_names
}
