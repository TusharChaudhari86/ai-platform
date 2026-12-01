output "platform_api" {
  description = "Platform API client ID, identifier URI, scope and app role IDs. APIM validates tokens against these (stages 13, 14)."
  value = {
    client_id      = azuread_application.platform_api.client_id
    identifier_uri = local.names.platform_api_uri
    scope_ids      = local.scope_ids
    app_role_ids   = local.app_role_ids
  }
}

output "vdi_client_id" {
  description = "Client ID developer tools use to sign users in."
  value       = azuread_application.vdi_client.client_id
}
