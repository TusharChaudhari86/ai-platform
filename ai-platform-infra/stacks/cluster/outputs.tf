output "cluster_id" {
  description = "ARO cluster ID."
  value       = module.aro.id
}

output "oidc_issuer_url" {
  description = "OIDC issuer the workload identities trust."
  value       = module.aro.oidc_issuer_url
}

output "api_server_url" {
  description = "Private API server URL for GitOps bootstrap."
  value       = module.aro.api_server_url
}

output "ingress_ip" {
  description = "Private ingress IP; the gateway stack's MCP backend host must resolve to it."
  value       = module.aro.ingress_ip
}

output "workload_client_ids" {
  description = "Client IDs to annotate on each service account (azure.workload.identity/client-id), keyed env|workload."
  value       = { for key, identity in module.workload_identity : key => identity.client_id }
}
