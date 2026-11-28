output "application_id" {
  description = "Resource ID (/applications/<object-id>) used by child resources in the onboarding root."
  value       = azuread_application_registration.api.id
}

output "client_id" {
  description = "Client ID of the platform API; an accepted token audience."
  value       = azuread_application_registration.api.client_id
}

output "identifier_uri" {
  description = "Application ID URI; the primary token audience."
  value       = azuread_application_identifier_uri.api.identifier_uri
}

output "service_principal_object_id" {
  description = "Object ID of the platform API service principal; the resource of app role assignments."
  value       = azuread_service_principal.api.object_id
}

output "scope_ids" {
  description = "Delegated scope IDs keyed by value."
  value       = local.scope_ids
}

output "role_ids" {
  description = "App role IDs keyed by value."
  value       = local.role_ids
}

output "client_ids" {
  description = "Client IDs of platform-owned clients."
  value       = { for key, client in local.platform_clients : key => client.client_id }
}
