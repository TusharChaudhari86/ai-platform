module "names" {
  source        = "../../modules/naming"
  zone          = var.zone
  location      = var.location
  unique_suffix = var.unique_suffix
}

# The registry lives in the zone's primary region (landing stack, registry.mode = "create").
module "registry_names" {
  source        = "../../modules/naming"
  zone          = var.zone
  location      = var.registry_primary_location
  unique_suffix = var.unique_suffix
}

locals {
  zone_names = module.names.zone
}

# Created by the landing stack, already holding its network and DNS rights.
data "azurerm_user_assigned_identity" "control_plane" {
  name                = local.zone_names.aks_identity
  resource_group_name = local.zone_names.rg_landing
}

data "azurerm_subnet" "aks" {
  for_each = {
    system = local.zone_names.subnet_system
    user   = local.zone_names.subnet_user
  }

  name                 = each.value
  virtual_network_name = local.zone_names.spoke_vnet
  resource_group_name  = local.zone_names.rg_landing
}

data "azurerm_container_registry" "platform" {
  name                = module.registry_names.zone.acr
  resource_group_name = module.registry_names.zone.rg_landing
}

module "aks" {
  source              = "../../modules/aks_cluster"
  name                = local.zone_names.aks_cluster
  location            = var.location
  resource_group_name = local.zone_names.rg_cluster
  cluster = merge(var.cluster, {
    node_resource_group_name = "rg-${local.zone_names.aks_cluster}-nodes"
  })
  control_plane_identity = {
    id           = data.azurerm_user_assigned_identity.control_plane.id
    principal_id = data.azurerm_user_assigned_identity.control_plane.principal_id
  }
  network = {
    system_subnet_id = data.azurerm_subnet.aks["system"].id
    user_subnet_id   = data.azurerm_subnet.aks["user"].id
  }
  registry_id = data.azurerm_container_registry.platform.id
  nodes       = var.nodes
  tags        = var.tags
}
