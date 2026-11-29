# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = { object_id = "00000000-0000-0000-0000-0000000000a1" }
  }

  mock_data "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks"
    }
  }

  mock_data "azurerm_virtual_network" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus"
    }
  }

  mock_data "azurerm_container_registry" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-nonprod-shared-eus/providers/Microsoft.ContainerRegistry/registries/acraiplatnonprodacme"
    }
  }

  mock_data "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-nonprod-shared-eus/providers/Microsoft.OperationalInsights/workspaces/log-aiplat-nonprod-eus"
    }
  }
}

variables {
  subscription_id    = "00000000-0000-0000-0000-000000000001"
  tenant_id          = "00000000-0000-0000-0000-000000000002"
  environment        = "dev"
  location           = "eastus"
  unique_suffix      = "acme"
  tags               = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  kubernetes_version = "1.36"
}

run "cluster_lives_in_the_env_group" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.name == "aks-aiplat-dev-eus" &&
      azurerm_kubernetes_cluster.this.resource_group_name == "rg-aiplat-dev-eus" &&
      azurerm_kubernetes_cluster.this.node_resource_group == "rg-aiplat-dev-eus-aks-nodes" &&
      azurerm_kubernetes_cluster.this.kubernetes_version == "1.36"
    )
    error_message = "One cluster per environment, in its own group."
  }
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
    condition = (
      azurerm_kubernetes_cluster.this.oidc_issuer_enabled &&
      azurerm_kubernetes_cluster.this.workload_identity_enabled
    )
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
      azurerm_kubernetes_cluster.this.network_profile[0].outbound_type == "loadBalancer"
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
      azurerm_kubernetes_cluster.this.default_node_pool[0].auto_scaling_enabled
    )
    error_message = "Azure Linux, encryption at host, autoscaling."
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

run "dev_values_use_one_small_node" {
  command = plan

  variables {
    aks_sku_tier               = "Free"
    system_node_pool           = { vm_size = "Standard_B2als_v2", min_count = 1, max_count = 2, os_disk_size_gb = 30 }
    user_node_pool             = null
    run_command_enabled        = true
    container_insights_enabled = false
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.sku_tier == "Free" &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].vm_size == "Standard_B2als_v2" &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].min_count == 1 &&
      !azurerm_kubernetes_cluster.this.default_node_pool[0].only_critical_addons_enabled &&
      length(azurerm_kubernetes_cluster_node_pool.user) == 0 &&
      azurerm_kubernetes_cluster.this.run_command_enabled &&
      length(azurerm_kubernetes_cluster.this.oms_agent) == 0
    )
    error_message = "DEV: Free tier, one small node running workloads, run command on, no Container Insights."
  }
}

run "identities_get_only_what_aks_needs" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.control_plane_network.role_definition_name == "Network Contributor" &&
      azurerm_role_assignment.control_plane_kubelet_operator.role_definition_name == "Managed Identity Operator" &&
      azurerm_role_assignment.kubelet_acr_pull.role_definition_name == "AcrPull" &&
      azurerm_role_assignment.cluster_admin.role_definition_name == "Azure Kubernetes Service RBAC Cluster Admin" &&
      azurerm_role_assignment.cluster_admin.principal_id == "00000000-0000-0000-0000-0000000000a1"
    )
    error_message = "Control plane manages the network and kubelet identity; kubelet pulls images; applier administers the cluster."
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
