# The environment's API Management instance: the single entry point for LLM
# and MCP traffic (plan D4). APIs and policies live in the gateway stack. Own
# state because it takes about 45 minutes to create.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  environment     = var.environment
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

locals {
  names      = module.naming.env
  ids        = module.naming.ids.env
  zone_names = module.naming.zone
  zone_ids   = module.naming.ids.zone
  tags       = merge(var.tags, { env = var.environment })
}

module "apim" {
  source = "../../../modules/apim_service"

  name                 = local.names.apim
  resource_group_name  = local.names.resource_group
  location             = var.location
  tags                 = local.tags
  public_ip_name       = local.names.apim_public_ip
  subnet_id            = local.ids.subnets["apim"]
  sku_name             = var.apim_sku_name
  virtual_network_type = var.apim_virtual_network_type
  publisher_name       = var.publisher_name
  publisher_email      = var.publisher_email

  token_exchange_identity_name = local.names.identities.apim
}

module "monitoring" {
  source = "../../../modules/monitoring"

  log_analytics_workspace_id = local.zone_ids.log_analytics
  diagnostic_setting_name    = local.zone_names.diagnostic_setting

  diagnostics = {
    apim = { target_resource_id = module.apim.id, log_categories = var.diagnostic_log_categories }
  }

  alert_name_format         = local.names.alert_format
  alert_resource_group_name = local.names.resource_group
  action_group_id           = local.zone_ids.action_group
  tags                      = local.tags

  # Off in DEV (alerts_enabled = false); on by default for other environments.
  alerts = { for key, alert in {
    apim-5xx = {
      scope            = module.apim.id
      description      = "APIM returned more than 5 server errors in 5 minutes."
      metric_namespace = "Microsoft.ApiManagement/service"
      metric_name      = "Requests"
      aggregation      = "Total"
      threshold        = 5
      dimension        = { name = "GatewayResponseCodeCategory", values = ["5XX"] }
    }
  } : key => alert if var.alerts_enabled }
}
