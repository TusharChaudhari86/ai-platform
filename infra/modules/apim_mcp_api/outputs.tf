output "paths" {
  description = "URL path per MCP server."
  value       = { for server, api in azurerm_api_management_api.mcp : server => api.path }
}

output "policies" {
  description = "Rendered policy XML per MCP server."
  value       = { for server, policy in azurerm_api_management_api_policy.mcp : server => policy.xml_content }
}
