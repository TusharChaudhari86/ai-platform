output "mcp_api_path" {
  description = "MCP API path; servers live at <gateway>/<path>/<server>. Null when MCP is not configured."
  value       = var.mcp == null ? null : azurerm_api_management_api.mcp[0].path
}

output "llm_api_path" {
  description = "LLM API path. Null when LLM is not configured."
  value       = var.llm == null ? null : azurerm_api_management_api.llm[0].path
}

output "kill_switch_named_values" {
  description = "Named values the on-call group may change during an incident."
  value       = sort(keys(azurerm_api_management_named_value.kill))
}
