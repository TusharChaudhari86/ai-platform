# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_user_assigned_identity.kubelet
  override_during = plan
  values = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-kubelet"
    client_id    = "00000000-0000-0000-0000-0000000000f1"
    principal_id = "00000000-0000-0000-0000-0000000000f2"
  }
}

override_resource {
  target          = azurerm_user_assigned_identity.control_plane
  override_during = plan
  values = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aks"
    principal_id = "00000000-0000-0000-0000-0000000000f3"
  }
}

override_resource {
  target          = azurerm_kubernetes_cluster.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ContainerService/managedClusters/aks-test"
  }
}

variables {
  name                        = "aks-test"
  resource_group_name         = "rg-test"
  location                    = "eastus"
  tenant_id                   = "00000000-0000-0000-0000-000000000002"
  node_resource_group         = "rg-test-nodes"
  control_plane_identity_name = "id-aks"
  kubelet_identity_name       = "id-kubelet"
  vnet_id                     = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test"
  system_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-aks-system"
  user_subnet_id              = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-aks-user"
  registry_id                 = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-shared/providers/Microsoft.ContainerRegistry/registries/crtest"
  log_analytics_workspace_id  = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-shared/providers/Microsoft.OperationalInsights/workspaces/log-test"
  cluster_admin_principal_ids = ["00000000-0000-0000-0000-0000000000a1"]
  kubernetes_version          = "1.36"
}

run "private_and_entra_only" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.private_cluster_enabled &&
      !azurerm_kubernetes_cluster.this.private_cluster_public_fqdn_enabled &&
      azurerm_kubernetes_cluster.this.local_account_disabled &&
      azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled
    )
    error_message = "Private API server, no local accounts, Azure RBAC."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oidc_issuer_enabled && azurerm_kubernetes_cluster.this.workload_identity_enabled
    error_message = "Workload identity is on."
  }
}

run "overlay_cilium_network" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.network_profile[0].network_plugin_mode == "overlay" &&
      azurerm_kubernetes_cluster.this.network_profile[0].network_data_plane == "cilium" &&
      azurerm_kubernetes_cluster.this.network_profile[0].network_policy == "cilium" &&
      azurerm_kubernetes_cluster.this.network_profile[0].outbound_type == "loadBalancer" &&
      azurerm_kubernetes_cluster.this.network_profile[0].dns_service_ip == "172.16.0.10"
    )
    error_message = "Azure CNI Overlay with Cilium (plan D3)."
  }
}

run "nodes_are_hardened" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.default_node_pool[0].os_sku == "AzureLinux" &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].host_encryption_enabled &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].auto_scaling_enabled &&
      endswith(azurerm_kubernetes_cluster.this.default_node_pool[0].vnet_subnet_id, "/subnets/snet-aks-system")
    )
    error_message = "Azure Linux, encryption at host, autoscaling, in the system subnet."
  }
}

run "production_defaults_split_pools" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.sku_tier == "Standard" &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].only_critical_addons_enabled &&
      length(azurerm_kubernetes_cluster_node_pool.user) == 1 &&
      !azurerm_kubernetes_cluster.this.run_command_enabled &&
      length(azurerm_kubernetes_cluster.this.oms_agent) == 1
    )
    error_message = "Defaults: SLA tier, separate user pool, no run command, Container Insights."
  }
}

run "cheap_values_use_one_small_node" {
  command = plan

  variables {
    sku_tier                   = "Free"
    system_node_pool           = { vm_size = "Standard_D2als_v6", min_count = 1, max_count = 2, os_disk_size_gb = 30 }
    user_node_pool             = null
    run_command_enabled        = true
    log_analytics_workspace_id = null
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.sku_tier == "Free" &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].vm_size == "Standard_D2als_v6" &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].min_count == 1 &&
      !azurerm_kubernetes_cluster.this.default_node_pool[0].only_critical_addons_enabled &&
      length(azurerm_kubernetes_cluster_node_pool.user) == 0 &&
      azurerm_kubernetes_cluster.this.run_command_enabled &&
      length(azurerm_kubernetes_cluster.this.oms_agent) == 0
    )
    error_message = "Free tier, one small node running workloads, run command on, no Container Insights."
  }
}

run "identities_get_only_what_aks_needs" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.control_plane_network.role_definition_name == "Network Contributor" &&
      endswith(azurerm_role_assignment.control_plane_network.scope, "/virtualNetworks/vnet-test") &&
      azurerm_role_assignment.control_plane_kubelet_operator.role_definition_name == "Managed Identity Operator" &&
      azurerm_role_assignment.kubelet_acr_pull[0].role_definition_name == "AcrPull" &&
      endswith(azurerm_role_assignment.kubelet_acr_pull[0].scope, "/registries/crtest") &&
      azurerm_role_assignment.cluster_admin["00000000-0000-0000-0000-0000000000a1"].role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin"
    )
    error_message = "Control plane manages the network and kubelet identity; kubelet pulls images; listed principals administer the cluster."
  }
}

run "rejects_old_kubernetes" {
  command = plan

  variables {
    kubernetes_version = "1.29"
  }

  expect_failures = [var.kubernetes_version]
}

run "rejects_a_patch_version" {
  command = plan

  variables {
    kubernetes_version = "1.36.5"
  }

  expect_failures = [var.kubernetes_version]
}

run "no_registry_role_without_a_registry" {
  command = plan

  variables {
    registry_id = null
  }

  assert {
    condition     = length(azurerm_role_assignment.kubelet_acr_pull) == 0
    error_message = "Without a registry the kubelet identity gets no AcrPull role."
  }
}
