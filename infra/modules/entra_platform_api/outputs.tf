output "client_id" {
  description = "Platform API client ID; the audience APIM validates tokens against."
  value       = azuread_application.platform_api.client_id
}

output "identifier_uri" {
  description = "Platform API identifier URI."
  value       = var.identifier_uri
}

output "scope_ids" {
  description = "Delegated scope IDs by value."
  value       = local.scope_ids
}

output "app_role_ids" {
  description = "App role IDs by value."
  value       = local.app_role_ids
}

output "vdi_client_id" {
  description = "Client ID developer tools use to sign users in."
  value       = azuread_application.vdi_client.client_id
}
