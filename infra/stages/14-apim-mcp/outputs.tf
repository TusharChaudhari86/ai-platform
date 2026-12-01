output "mcp_endpoints" {
  description = "Base URL per MCP server."
  value       = { for server, _ in var.mcp_servers : server => "https://${local.names.apim}.azure-api.net/ai/mcp/${server}" }
}
