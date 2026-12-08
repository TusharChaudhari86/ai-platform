output "fragment_id" {
  description = "Policy fragment name to include: <include-fragment fragment-id=\"...\" />."
  value       = azurerm_api_management_policy_fragment.edge_event.name
}

output "logger_names" {
  description = "Logger names by path (llm, mcp)."
  value       = { for key, l in azurerm_api_management_logger.this : key => l.name }
}
