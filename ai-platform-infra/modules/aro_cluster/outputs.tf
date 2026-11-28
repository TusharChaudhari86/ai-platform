output "id" {
  description = "Cluster ID."
  value       = azurerm_redhat_openshift_cluster.this.id
}

output "oidc_issuer_url" {
  description = "OIDC issuer that workload identities federate with."
  value       = data.azapi_resource.cluster.output.properties.clusterProfile.oidcIssuer
}

output "api_server_url" {
  description = "Private API server URL."
  value       = azurerm_redhat_openshift_cluster.this.api_server_profile[0].url
}

output "ingress_ip" {
  description = "Private ingress IP; the APIM MCP backend resolves to it."
  value       = azurerm_redhat_openshift_cluster.this.ingress_profile[0].ip_address
}

output "console_url" {
  description = "Private console URL."
  value       = azurerm_redhat_openshift_cluster.this.console_url
}
