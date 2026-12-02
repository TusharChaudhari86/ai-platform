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

output "mcp_gateway_api" {
  description = "mcp-gateway API client ID (the audience mcp-gateway checks), identifier URI and forwarder."
  value = {
    client_id           = module.entra_mcp_gateway_api.client_id
    identifier_uri      = module.entra_mcp_gateway_api.identifier_uri
    forwarder_client_id = module.entra_platform_api.client_id
  }
}

output "res_groups" {
  description = "Access groups by key: name, object ID and what each grants. grant-access.py reads it."
  value       = module.res_groups.groups
}
