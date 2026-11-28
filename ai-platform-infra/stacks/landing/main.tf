module "names" {
  source        = "../../modules/naming"
  zone          = var.zone
  location      = var.location
  unique_suffix = var.unique_suffix
}

module "primary_names" {
  source        = "../../modules/naming"
  zone          = var.zone
  location      = var.registry.primary_location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.zone
  rg    = local.names.rg_landing
}

module "network" {
  source              = "../../modules/network_spoke"
  names               = local.names
  location            = var.location
  resource_group_name = local.rg
  network             = var.network
  tags                = var.tags
}

resource "azurerm_log_analytics_workspace" "this" {
  count = var.log_analytics.mode == "create" ? 1 : 0

  name                         = local.names.log_analytics
  location                     = var.location
  resource_group_name          = local.rg
  sku                          = "PerGB2018"
  retention_in_days            = var.log_analytics.retention_days
  local_authentication_enabled = false
  tags                         = var.tags
}

locals {
  workspace_id = var.log_analytics.mode == "create" ? azurerm_log_analytics_workspace.this[0].id : var.log_analytics.workspace_id
}

resource "azurerm_application_insights" "this" {
  name                         = local.names.app_insights
  location                     = var.location
  resource_group_name          = local.rg
  application_type             = "other"
  workspace_id                 = local.workspace_id
  local_authentication_enabled = false
  tags                         = var.tags
}
