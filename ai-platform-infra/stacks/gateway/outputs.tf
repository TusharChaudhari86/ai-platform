output "platform_api" {
  description = "Platform API identifiers for clients, the onboarding root and the gateway configuration."
  value = {
    client_id      = module.platform_api.client_id
    identifier_uri = module.platform_api.identifier_uri
    client_ids     = module.platform_api.client_ids
  }
}

output "api_paths" {
  description = "MCP and LLM paths on the APIM gateway."
  value = {
    mcp = module.apim.mcp_api_path
    llm = module.apim.llm_api_path
  }
}

output "kill_switch_named_values" {
  description = "Named values the on-call group changes during an incident."
  value       = module.apim.kill_switch_named_values
}
