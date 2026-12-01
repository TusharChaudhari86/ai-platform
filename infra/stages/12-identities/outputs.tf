output "mcp_gateway_identity" {
  description = "Client ID to put on the mcp-gateway service account (azure.workload.identity/client-id)."
  value = {
    client_id       = azurerm_user_assigned_identity.mcp_gateway.client_id
    principal_id    = azurerm_user_assigned_identity.mcp_gateway.principal_id
    namespace       = var.mcp_gateway_namespace
    service_account = var.mcp_gateway_service_account
  }
}
