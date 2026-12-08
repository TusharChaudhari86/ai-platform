# What a zone's environments really share: the log workspace, the container
# registry, and where alerts and budget warnings go.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

locals {
  names = module.naming.zone
  ids   = module.naming.ids.zone
  tags  = merge(var.tags, { env = var.zone })
}

module "log_analytics" {
  source = "../../../modules/log_analytics"

  name                     = local.names.log_analytics
  resource_group_name      = local.names.resource_group
  location                 = var.location
  tags                     = local.tags
  retention_days           = var.log_retention_days
  daily_quota_gb           = var.log_daily_quota_gb
  public_ingestion_enabled = var.log_public_ingestion_enabled
  public_query_enabled     = var.log_public_query_enabled
}

module "container_registry" {
  source = "../../../modules/container_registry"
  count  = var.container_registry_enabled ? 1 : 0

  name                 = local.names.container_registry
  resource_group_name  = local.names.resource_group
  location             = var.location
  tags                 = local.tags
  sku                  = var.registry_sku
  allowed_ips          = var.registry_sku == "Premium" ? var.operator_ips : []
  pusher_principal_ids = var.operator_object_ids
}

module "cost_alerting" {
  source = "../../../modules/cost_alerting"

  action_group_name       = local.names.action_group
  action_group_short_name = local.names.action_group_short
  resource_group_name     = local.names.resource_group
  tags                    = local.tags
  alert_email             = var.alert_email
  budget_name             = local.names.budget
  subscription_id         = var.subscription_id
  monthly_budget          = var.monthly_budget
  budget_start_date       = var.budget_start_date
}

# Logs of this stack's own resources, plus the state account: bootstrap runs
# before the workspace exists, so its diagnostics live here.
module "monitoring" {
  source = "../../../modules/monitoring"

  log_analytics_workspace_id = module.log_analytics.id
  diagnostic_setting_name    = local.names.diagnostic_setting

  diagnostics = merge(var.container_registry_enabled ? {
    registry = {
      target_resource_id = module.container_registry[0].id
      log_categories     = var.diagnostic_log_categories.registry
    }
    } : {}, {
    state_blobs = {
      target_resource_id = "${local.ids.state_storage}/blobServices/default"
      log_categories     = var.diagnostic_log_categories.state_blobs
    }
    # Subscription Activity Log (free to ingest): kill switch values, API
    # policies and role assignments for the access-change log (logging plan L7).
    activity_log = {
      target_resource_id = "/subscriptions/${var.subscription_id}"
      log_categories     = var.activity_log_categories
    }
  })
}

# Usage, authentication, authorization and evidence logs (logging plan): the
# tables log-ingest writes to, the functions dashboards query, the workbook.
module "log_schema" {
  source = "../../../modules/log_schema"

  table_names = local.names.log_tables
}

module "log_tables" {
  source = "../../../modules/log_tables"

  workspace_id = module.log_analytics.id
  tables       = module.log_schema.tables
  model_prices = var.model_prices
  tags         = local.tags

  workbook = var.log_workbook_enabled ? {
    resource_group_name = local.names.resource_group
    location            = var.location
    display_name        = "AI platform usage (${var.zone})"
  } : null
}
