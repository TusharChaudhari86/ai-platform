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
  description = "Client ID to put on the mcp-gateway service account (azure.workload.identity/client-id); null while mcp_gateway_identity_enabled is false."
  value = var.mcp_gateway_identity_enabled ? {
    client_id       = module.mcp_gateway_identity[0].client_id
    namespace       = var.mcp_gateway_namespace
    service_account = var.mcp_gateway_service_account
  } : null
}

output "alerts" {
  description = "Alert rule names."
  value       = module.monitoring.alert_names
}

output "log_ingest_identity" {
  description = "Client ID to put on the log-ingest service account; null while log_ingest_identity_enabled is false."
  value = var.log_ingest_identity_enabled ? {
    client_id       = module.log_ingest_identity[0].client_id
    namespace       = var.mcp_gateway_namespace
    service_account = var.log_ingest_service_account
  } : null
}
