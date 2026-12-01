output "gateway_url" {
  description = "Base URL of the environment's APIM gateway."
  value       = data.azurerm_api_management.this.gateway_url
}

output "llm_path" {
  description = "Path of the LLM API; append the Azure OpenAI path, for example /v1/chat/completions."
  value       = module.llm_api.path
}

output "mcp_paths" {
  description = "Path per MCP server."
  value       = module.mcp_api.paths
}

output "platform_api_uri" {
  description = "Identifier URI callers request tokens for."
  value       = local.names.platform_api_uri
}

output "stub" {
  description = "What deploy-stub.sh needs to run the mcp-gateway stand-in."
  value = {
    resource_group     = local.names.resource_group
    aks_name           = local.names.aks
    registry_name      = module.naming.zone.container_registry
    apim_subnet_prefix = data.azurerm_subnet.apim.address_prefixes[0]
    servers            = { for name, server in var.mcp_servers : name => server.backend_url }
  }
}
