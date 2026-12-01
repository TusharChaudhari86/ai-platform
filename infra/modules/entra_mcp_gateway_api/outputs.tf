output "client_id" {
  description = "mcp-gateway API client ID; the audience mcp-gateway checks on server tokens."
  value       = azuread_application.this.client_id
}

output "identifier_uri" {
  description = "mcp-gateway API identifier URI; APIM requests server tokens for it."
  value       = var.identifier_uri
}

output "scope_ids" {
  description = "Delegated scope IDs by value."
  value       = { (local.scope_value) = local.scope_id }
}

output "app_role_ids" {
  description = "App role IDs by value."
  value       = { (local.role_value) = local.role_id, (local.user_role_value) = local.user_role_id }
}
