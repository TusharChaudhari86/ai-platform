output "paths" {
  description = "URL path per MCP server."
  value       = { for server, api in azurerm_api_management_api.mcp : server => api.path }
}
