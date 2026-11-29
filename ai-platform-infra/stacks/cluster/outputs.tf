output "cluster_id" {
  description = "AKS cluster ID."
  value       = module.aks.id
}

output "oidc_issuer_url" {
  description = "OIDC issuer the workload identities trust."
  value       = module.aks.oidc_issuer_url
}

output "private_fqdn" {
  description = "Private API server FQDN for GitOps bootstrap."
  value       = module.aks.private_fqdn
}

output "workload_client_ids" {
  description = "Client IDs to annotate on each service account (azure.workload.identity/client-id), keyed env|workload."
  value       = { for key, identity in module.workload_identity : key => identity.client_id }
}
