output "client_id" {
  description = "Client ID to put on the service account (azure.workload.identity/client-id)."
  value       = azurerm_user_assigned_identity.this.client_id
}

output "principal_id" {
  description = "Object ID of the identity."
  value       = azurerm_user_assigned_identity.this.principal_id
}

output "id" {
  description = "Identity resource ID."
  value       = azurerm_user_assigned_identity.this.id
}
