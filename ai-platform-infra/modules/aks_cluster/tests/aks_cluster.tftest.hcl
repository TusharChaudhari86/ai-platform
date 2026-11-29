mock_provider "azurerm" {
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-aiplat-nonprod-cluster-eus/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-kubelet"
      principal_id = "00000000-0000-0000-0000-0000000000b1"
      client_id    = "00000000-0000-0000-0000-0000000000b2"
    }
  }
  mock_resource "azurerm_kubernetes_cluster" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-aiplat-nonprod-cluster-eus/providers/Microsoft.ContainerService/managedClusters/aks-aiplat-nonprod-eus"
      oidc_issuer_url = "https://eastus.oic.prod-aks.azure.com/tenant/abc/"
    }
  }
}

variables {
  name                = "aks-aiplat-nonprod-eus"
  location            = "eastus"
  resource_group_name = "rg-aiplat-nonprod-cluster-eus"
  cluster = {
    kubernetes_version       = "1.33"
    node_resource_group_name = "rg-aks-aiplat-nonprod-eus-nodes"
    private_dns_zone_id      = "/subscriptions/00000000-0000-0000-0000-0000000000aa/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.eastus.azmk8s.io"
    admin_group_object_ids   = ["00000000-0000-0000-0000-0000000000ad"]
  }
  control_plane_identity = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-aiplat-nonprod-landing-eus/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aiplat-nonprod-aks-eus"
    principal_id = "00000000-0000-0000-0000-0000000000c1"
  }
  network = {
    system_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/snet-aks-system"
    user_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/snet-aks-user"
  }
  registry_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerRegistry/registries/craiplatnonprodacme"
  tags        = { owner = "ai-platform" }
}

run "cluster_is_private_entra_only_and_secretless" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.private_cluster_enabled &&
      !azurerm_kubernetes_cluster.this.private_cluster_public_fqdn_enabled &&
      endswith(azurerm_kubernetes_cluster.this.private_dns_zone_id, "privatelink.eastus.azmk8s.io")
    )
    error_message = "API server must be private, resolved only through the central zone."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.local_account_disabled &&
      !azurerm_kubernetes_cluster.this.run_command_enabled &&
      azurerm_kubernetes_cluster.this.azure_active_directory_role_based_access_control[0].azure_rbac_enabled
    )
    error_message = "Only Entra identities with Azure RBAC may reach the API server."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oidc_issuer_enabled && azurerm_kubernetes_cluster.this.workload_identity_enabled
    error_message = "Workload identity is how the gateway reaches Key Vault, Event Hubs and storage without secrets."
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.sku_tier == "Standard" && azurerm_kubernetes_cluster.this.azure_policy_enabled
    error_message = "Production-grade control plane SLA and Azure Policy add-on are required."
  }
}

run "network_is_overlay_with_policy_and_firewall_egress" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.network_profile[0].network_plugin_mode == "overlay" &&
      azurerm_kubernetes_cluster.this.network_profile[0].network_policy == "cilium" &&
      azurerm_kubernetes_cluster.this.network_profile[0].outbound_type == "userDefinedRouting"
    )
    error_message = "Overlay pods, enforced network policy and egress only through the firewall route."
  }
}

run "pools_are_zonal_autoscaled_fips_and_split_by_role" {
  command = plan

  assert {
    condition = (
      azurerm_kubernetes_cluster.this.default_node_pool[0].only_critical_addons_enabled &&
      length(azurerm_kubernetes_cluster.this.default_node_pool[0].zones) == 3 &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].fips_enabled &&
      azurerm_kubernetes_cluster.this.default_node_pool[0].host_encryption_enabled
    )
    error_message = "System pool: add-ons only, three zones, FIPS, host encryption."
  }

  assert {
    condition = (
      azurerm_kubernetes_cluster_node_pool.user.mode == "User" &&
      azurerm_kubernetes_cluster_node_pool.user.auto_scaling_enabled &&
      azurerm_kubernetes_cluster_node_pool.user.min_count == 3 &&
      endswith(azurerm_kubernetes_cluster_node_pool.user.vnet_subnet_id, "/snet-aks-user")
    )
    error_message = "User pool runs platform workloads on its own subnet, at least three nodes."
  }
}

run "identities_have_only_the_rights_aks_needs" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.control_plane_operates_kubelet.role_definition_name == "Managed Identity Operator" &&
      azurerm_role_assignment.control_plane_operates_kubelet.principal_id == "00000000-0000-0000-0000-0000000000c1" &&
      azurerm_role_assignment.kubelet_pulls_images.role_definition_name == "AcrPull" &&
      endswith(azurerm_role_assignment.kubelet_pulls_images.scope, "/registries/craiplatnonprodacme")
    )
    error_message = "Control plane operates only the kubelet identity; kubelet only pulls from the platform registry."
  }
}

run "no_log_analytics_means_no_monitoring_addon" {
  command = plan

  assert {
    condition     = length(azurerm_kubernetes_cluster.this.oms_agent) == 0
    error_message = "Monitoring add-on only when a workspace is given."
  }
}

run "monitoring_uses_managed_identity_auth" {
  command = plan

  variables {
    cluster = {
      kubernetes_version         = "1.33"
      node_resource_group_name   = "rg-aks-aiplat-nonprod-eus-nodes"
      private_dns_zone_id        = "System"
      admin_group_object_ids     = ["00000000-0000-0000-0000-0000000000ad"]
      log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/log"
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.oms_agent[0].msi_auth_for_monitoring_enabled
    error_message = "Container insights must authenticate with managed identity."
  }
}

run "rejects_free_tier" {
  command = plan

  variables {
    cluster = {
      kubernetes_version       = "1.33"
      sku_tier                 = "Free"
      node_resource_group_name = "n"
      private_dns_zone_id      = "System"
      admin_group_object_ids   = ["00000000-0000-0000-0000-0000000000ad"]
    }
  }

  expect_failures = [var.cluster]
}

run "rejects_a_private_dns_zone_that_is_not_aks" {
  command = plan

  variables {
    cluster = {
      kubernetes_version       = "1.33"
      node_resource_group_name = "n"
      private_dns_zone_id      = "/subscriptions/00000000-0000-0000-0000-0000000000aa/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
      admin_group_object_ids   = ["00000000-0000-0000-0000-0000000000ad"]
    }
  }

  expect_failures = [var.cluster]
}

run "rejects_no_admin_group" {
  command = plan

  variables {
    cluster = {
      kubernetes_version       = "1.33"
      node_resource_group_name = "n"
      private_dns_zone_id      = "System"
      admin_group_object_ids   = []
    }
  }

  expect_failures = [var.cluster]
}

run "rejects_fewer_than_three_user_nodes" {
  command = plan

  variables {
    nodes = { user_min_count = 1 }
  }

  expect_failures = [var.nodes]
}

run "rejects_kubernetes_older_than_1_32" {
  command = plan

  variables {
    cluster = {
      kubernetes_version       = "1.31"
      node_resource_group_name = "n"
      private_dns_zone_id      = "System"
      admin_group_object_ids   = ["00000000-0000-0000-0000-0000000000ad"]
    }
  }

  expect_failures = [var.cluster]
}

run "none_turns_automatic_upgrades_off" {
  command = plan

  variables {
    cluster = {
      kubernetes_version        = "1.33"
      node_resource_group_name  = "n"
      private_dns_zone_id       = "System"
      admin_group_object_ids    = ["00000000-0000-0000-0000-0000000000ad"]
      automatic_upgrade_channel = "none"
    }
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.automatic_upgrade_channel == null
    error_message = "none must reach the provider as unset, because it is not a provider value."
  }
}

run "node_image_channel_requires_node_image_os_channel" {
  command = plan

  variables {
    cluster = {
      kubernetes_version        = "1.33"
      node_resource_group_name  = "n"
      private_dns_zone_id       = "System"
      admin_group_object_ids    = ["00000000-0000-0000-0000-0000000000ad"]
      automatic_upgrade_channel = "node-image"
      node_os_upgrade_channel   = "SecurityPatch"
    }
  }

  expect_failures = [var.cluster]
}
