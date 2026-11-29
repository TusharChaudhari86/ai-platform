resource "azurerm_kubernetes_cluster" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  node_resource_group = var.cluster.node_resource_group_name
  kubernetes_version  = var.cluster.kubernetes_version
  sku_tier            = var.cluster.sku_tier
  dns_prefix          = var.name
  tags                = var.tags

  # Private API server, resolved through the central private DNS zone.
  private_cluster_enabled             = true
  private_cluster_public_fqdn_enabled = false
  private_dns_zone_id                 = var.cluster.private_dns_zone_id

  # Entra sign-in and Azure RBAC only; no static admin kubeconfig, no run command.
  local_account_disabled            = true
  role_based_access_control_enabled = true
  run_command_enabled               = false

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = true
    admin_group_object_ids = var.cluster.admin_group_object_ids
  }

  # Secretless workloads (plan §4): pods federate with Entra through this issuer.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  automatic_upgrade_channel = var.cluster.automatic_upgrade_channel == "none" ? null : var.cluster.automatic_upgrade_channel
  node_os_upgrade_channel   = var.cluster.node_os_upgrade_channel
  azure_policy_enabled      = true
  image_cleaner_enabled     = true

  identity {
    type         = "UserAssigned"
    identity_ids = [var.control_plane_identity.id]
  }

  kubelet_identity {
    user_assigned_identity_id = azurerm_user_assigned_identity.kubelet.id
    client_id                 = azurerm_user_assigned_identity.kubelet.client_id
    object_id                 = azurerm_user_assigned_identity.kubelet.principal_id
  }

  # Azure CNI Overlay with Cilium: pods off the VNet address space, network policy
  # enforced. Egress follows the route table to the firewall.
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    outbound_type       = "userDefinedRouting"
    load_balancer_sku   = "standard"
    pod_cidr            = var.cluster.pod_cidr
    service_cidr        = var.cluster.service_cidr
    dns_service_ip      = var.cluster.dns_service_ip
  }

  # System pool runs cluster add-ons only; platform workloads go to the user pool.
  default_node_pool {
    name                         = "system"
    vm_size                      = var.nodes.system_vm_size
    vnet_subnet_id               = var.network.system_subnet_id
    zones                        = var.nodes.zones
    auto_scaling_enabled         = true
    min_count                    = var.nodes.system_min_count
    max_count                    = var.nodes.system_max_count
    only_critical_addons_enabled = true
    os_sku                       = "AzureLinux"
    os_disk_size_gb              = var.nodes.os_disk_size_gb
    fips_enabled                 = var.cluster.fips_enabled
    host_encryption_enabled      = var.nodes.host_encryption_enabled
    temporary_name_for_rotation  = "systemtmp"

    upgrade_settings {
      max_surge = "33%"
    }
  }

  # Fixed pools with the cluster autoscaler, not node auto-provisioning.
  node_provisioning_profile {
    mode = "Manual"
  }

  dynamic "oms_agent" {
    for_each = var.cluster.log_analytics_workspace_id == null ? [] : [var.cluster.log_analytics_workspace_id]

    content {
      log_analytics_workspace_id      = oms_agent.value
      msi_auth_for_monitoring_enabled = true
    }
  }

  lifecycle {
    # The cluster autoscaler owns node counts.
    ignore_changes = [default_node_pool[0].node_count]
  }

  depends_on = [
    azurerm_role_assignment.control_plane_operates_kubelet,
    azurerm_role_assignment.kubelet_pulls_images,
  ]
}

resource "azurerm_kubernetes_cluster_node_pool" "user" {
  name                        = "user"
  kubernetes_cluster_id       = azurerm_kubernetes_cluster.this.id
  mode                        = "User"
  vm_size                     = var.nodes.user_vm_size
  vnet_subnet_id              = var.network.user_subnet_id
  zones                       = var.nodes.zones
  auto_scaling_enabled        = true
  min_count                   = var.nodes.user_min_count
  max_count                   = var.nodes.user_max_count
  os_sku                      = "AzureLinux"
  os_disk_size_gb             = var.nodes.os_disk_size_gb
  fips_enabled                = var.cluster.fips_enabled
  host_encryption_enabled     = var.nodes.host_encryption_enabled
  temporary_name_for_rotation = "usertmp"
  node_labels                 = { "aiplat/pool" = "user" }
  tags                        = var.tags

  upgrade_settings {
    max_surge = "33%"
  }

  lifecycle {
    ignore_changes = [node_count]
  }
}
