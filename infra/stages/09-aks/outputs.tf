output "aks" {
  description = "Cluster name, ID, OIDC issuer (for workload identity in stage 12) and node resource group."
  value = {
    name                = azurerm_kubernetes_cluster.this.name
    id                  = azurerm_kubernetes_cluster.this.id
    oidc_issuer_url     = azurerm_kubernetes_cluster.this.oidc_issuer_url
    node_resource_group = azurerm_kubernetes_cluster.this.node_resource_group
  }
}

output "kubelet_identity" {
  description = "Identity nodes use to pull images."
  value = {
    client_id    = azurerm_user_assigned_identity.kubelet.client_id
    principal_id = azurerm_user_assigned_identity.kubelet.principal_id
  }
}
