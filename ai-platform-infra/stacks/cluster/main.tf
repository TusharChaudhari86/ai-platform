module "names" {
  source        = "../../modules/naming"
  zone          = var.zone
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  zone_names = module.names.zone
}

data "azurerm_virtual_network" "spoke" {
  name                = local.zone_names.spoke_vnet
  resource_group_name = local.zone_names.rg_landing
}

data "azurerm_subnet" "aro" {
  for_each = {
    master = local.zone_names.subnet_master
    worker = local.zone_names.subnet_worker
  }

  name                 = each.value
  virtual_network_name = local.zone_names.spoke_vnet
  resource_group_name  = local.zone_names.rg_landing
}

data "azurerm_route_table" "aro" {
  name                = local.zone_names.aro_route
  resource_group_name = local.zone_names.rg_landing
}

module "aro" {
  source              = "../../modules/aro_cluster"
  name                = local.zone_names.aro_cluster
  location            = var.location
  resource_group_name = local.zone_names.rg_cluster
  cluster = merge(var.cluster, {
    managed_resource_group_name = "rg-${local.zone_names.aro_cluster}-managed"
  })
  pull_secret = var.pull_secret
  network = {
    vnet_id          = data.azurerm_virtual_network.spoke.id
    master_subnet_id = data.azurerm_subnet.aro["master"].id
    worker_subnet_id = data.azurerm_subnet.aro["worker"].id
    route_table_id   = data.azurerm_route_table.aro.id
  }
  nodes                       = var.nodes
  resource_provider_object_id = var.resource_provider_object_id
  tags                        = var.tags
}
