output "aks" {
  description = "Cluster name, resource group, OIDC issuer and node resource group."
  value = {
    name                = module.aks.name
    resource_group      = local.names.resource_group
    oidc_issuer_url     = module.aks.oidc_issuer_url
    node_resource_group = module.aks.node_resource_group
  }
}

output "mcp_gateway_identity" {
  description = "Client ID to put on the mcp-gateway service account (azure.workload.identity/client-id)."
  value = {
    client_id       = module.mcp_gateway_identity.client_id
    namespace       = var.mcp_gateway_namespace
    service_account = var.mcp_gateway_service_account
  }
}

output "alerts" {
  description = "Alert rule names."
  value       = module.monitoring.alert_names
}
