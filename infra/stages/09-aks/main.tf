module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  tags  = merge(var.tags, { env = var.environment })
}

data "azurerm_client_config" "current" {}

# --- Created by earlier stages; looked up by name (plan D17) --------------------

data "azurerm_resource_group" "env" {
  name = local.names.rg_env
}

data "azurerm_virtual_network" "this" {
  name                = local.names.vnet
  resource_group_name = local.names.rg_env
}

data "azurerm_subnet" "aks" {
  for_each = toset(["aks_system", "aks_user"])

  name                 = local.names.subnets[each.key]
  virtual_network_name = local.names.vnet
  resource_group_name  = local.names.rg_env
}

data "azurerm_container_registry" "this" {
  name                = local.names.registry
  resource_group_name = local.names.rg_shared
}

data "azurerm_log_analytics_workspace" "this" {
  count = var.container_insights_enabled ? 1 : 0

  name                = local.names.log_analytics
  resource_group_name = local.names.rg_shared
}

# --- Identities and the rights AKS needs before it is created -------------------

# Control plane: manages the load balancer and node NICs in the VNet.
resource "azurerm_user_assigned_identity" "control_plane" {
  name                = local.names.aks_identity
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  tags                = local.tags
}

# Kubelet: pulls images on every node.
resource "azurerm_user_assigned_identity" "kubelet" {
  name                = local.names.aks_kubelet_identity
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "control_plane_network" {
  scope                = data.azurerm_virtual_network.this.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.control_plane.principal_id
}

resource "azurerm_role_assignment" "control_plane_kubelet_operator" {
  scope                = azurerm_user_assigned_identity.kubelet.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.control_plane.principal_id
}

resource "azurerm_role_assignment" "kubelet_acr_pull" {
  scope                = data.azurerm_container_registry.this.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.kubelet.principal_id
}

# --- Cluster --------------------------------------------------------------------

resource "azurerm_kubernetes_cluster" "this" {
  name                = local.names.aks
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  dns_prefix          = local.names.aks
  node_resource_group = local.names.aks_node_rg
  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.aks_sku_tier
  tags                = local.tags

  # API server only on a private endpoint in the VNet.
  private_cluster_enabled             = true
  private_dns_zone_id                 = "System"
  private_cluster_public_fqdn_enabled = false
  run_command_enabled                 = var.run_command_enabled

  # Entra sign-in and Azure roles only; no local admin certificate.
  local_account_disabled            = true
  role_based_access_control_enabled = true

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = var.tenant_id
  }

  # Workload identity: pods get Entra tokens without secrets (stage 12).
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"
  image_cleaner_enabled     = true

  image_cleaner_interval_hours = 48

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.control_plane.id]
  }

  kubelet_identity {
    client_id                 = azurerm_user_assigned_identity.kubelet.client_id
    object_id                 = azurerm_user_assigned_identity.kubelet.principal_id
    user_assigned_identity_id = azurerm_user_assigned_identity.kubelet.id
  }

  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_node_pool.vm_size
    vnet_subnet_id               = data.azurerm_subnet.aks["aks_system"].id
    auto_scaling_enabled         = true
    min_count                    = var.system_node_pool.min_count
    max_count                    = var.system_node_pool.max_count
    os_sku                       = "AzureLinux"
    os_disk_type                 = "Managed"
    os_disk_size_gb              = var.system_node_pool.os_disk_size_gb
    host_encryption_enabled      = true
    only_critical_addons_enabled = var.user_node_pool != null
    temporary_name_for_rotation  = "systemtmp"

    upgrade_settings {
      max_surge = "1"
    }
  }

  # Pods get addresses from an overlay range, not the VNet. Ranges must not
  # overlap the VNet or anything peered with it.
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    outbound_type       = var.aks_outbound_type
    load_balancer_sku   = "standard"
    pod_cidr            = "192.168.0.0/16"
    service_cidr        = "172.16.0.0/16"
    dns_service_ip      = "172.16.0.10"
  }

  dynamic "oms_agent" {
    for_each = var.container_insights_enabled ? [1] : []

    content {
      log_analytics_workspace_id      = data.azurerm_log_analytics_workspace.this[0].id
      msi_auth_for_monitoring_enabled = true
    }
  }

  node_provisioning_profile {
    mode = "Manual"
  }

  depends_on = [
    azurerm_role_assignment.control_plane_network,
    azurerm_role_assignment.control_plane_kubelet_operator,
  ]
}

resource "azurerm_kubernetes_cluster_node_pool" "user" {
  count = var.user_node_pool == null ? 0 : 1

  name                    = "user"
  kubernetes_cluster_id   = azurerm_kubernetes_cluster.this.id
  mode                    = "User"
  vm_size                 = var.user_node_pool.vm_size
  vnet_subnet_id          = data.azurerm_subnet.aks["aks_user"].id
  auto_scaling_enabled    = true
  min_count               = var.user_node_pool.min_count
  max_count               = var.user_node_pool.max_count
  os_sku                  = "AzureLinux"
  os_disk_type            = "Managed"
  os_disk_size_gb         = var.user_node_pool.os_disk_size_gb
  host_encryption_enabled = true
  tags                    = local.tags

  upgrade_settings {
    max_surge = "1"
  }
}

# Whoever applies this stage administers the cluster through Entra.
resource "azurerm_role_assignment" "cluster_admin" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}
