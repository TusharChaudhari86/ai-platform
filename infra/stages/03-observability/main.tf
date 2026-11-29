module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names       = module.names.names
  env_tags    = merge(var.tags, { env = var.environment })
  shared_tags = merge(var.tags, { env = module.names.zone })
}

# Created by stage 1; looked up by name (plan D17).
data "azurerm_resource_group" "shared" {
  name = local.names.rg_shared
}

data "azurerm_resource_group" "env" {
  name = local.names.rg_env
}

# One workspace per zone, shared by DEV and later UAT. Every diagnostic setting
# (stage 15) and App Insights write here.
resource "azurerm_log_analytics_workspace" "this" {
  name                = local.names.log_analytics
  resource_group_name = data.azurerm_resource_group.shared.name
  location            = var.location
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  daily_quota_gb      = coalesce(var.log_daily_quota_gb, -1)
  tags                = local.shared_tags

  # Entra only: no workspace keys for agents or the query API.
  local_authentication_enabled = false

  # Access by resource: a team can read logs of resources it has rights on,
  # without rights on the whole workspace.
  allow_resource_only_permissions = true

  internet_ingestion_access_type = var.public_ingestion_enabled ? "Enabled" : "Disabled"
  internet_query_access_type     = var.public_query_enabled ? "Enabled" : "Disabled"
}

# Per environment, in the environment's group; its data lives in the shared workspace.
resource "azurerm_application_insights" "this" {
  name                = local.names.app_insights
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  application_type    = "web"
  workspace_id        = azurerm_log_analytics_workspace.this.id
  retention_in_days   = var.log_retention_days # Azure default is 90
  tags                = local.env_tags

  # Services send telemetry with their managed identity (role granted in stage 12),
  # not with the instrumentation key alone.
  local_authentication_enabled = false
  ip_masking_enabled           = true

  internet_ingestion_enabled = var.public_ingestion_enabled
  internet_query_enabled     = var.public_query_enabled
}
