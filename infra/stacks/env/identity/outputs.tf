output "platform_api" {
  description = "Platform API client ID, identifier URI, scope and app role IDs."
  value = {
    client_id      = module.entra_platform_api.client_id
    identifier_uri = module.entra_platform_api.identifier_uri
    scope_ids      = module.entra_platform_api.scope_ids
    app_role_ids   = module.entra_platform_api.app_role_ids
  }
}

output "vdi_client_id" {
  description = "Client ID developer tools use to sign users in."
  value       = module.entra_platform_api.vdi_client_id
}
