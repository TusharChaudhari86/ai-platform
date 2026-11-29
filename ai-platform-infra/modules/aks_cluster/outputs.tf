output "id" {
  description = "Cluster ID."
  value       = azurerm_kubernetes_cluster.this.id
}

output "oidc_issuer_url" {
  description = "OIDC issuer that workload identities federate with."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "private_fqdn" {
  description = "Private API server FQDN for GitOps bootstrap."
  value       = azurerm_kubernetes_cluster.this.private_fqdn
}

output "node_resource_group_id" {
  description = "Resource group AKS manages for nodes and load balancers."
  value       = azurerm_kubernetes_cluster.this.node_resource_group_id
}

output "kubelet_identity" {
  description = "Kubelet identity IDs."
  value = {
    client_id    = azurerm_user_assigned_identity.kubelet.client_id
    principal_id = azurerm_user_assigned_identity.kubelet.principal_id
  }
}
