# The environment's data services: Key Vault, the audit pipeline and Azure OpenAI.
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

locals {
  # Subnets admitted by each service's firewall, through the service endpoints
  # the foundation stack enables. IDs are built from names (plan D17).
  aks_subnet_ids  = [for key in ["aks_system", "aks_user"] : local.ids.subnets[key] if contains(var.subnets, key)]
  apim_subnet_ids = [local.ids.subnets["apim"]]

  operator_ips        = var.operator_access_enabled ? var.operator_ips : []
  operator_object_ids = var.operator_access_enabled ? var.operator_object_ids : []
}

# Holds the credentials mcp-gateway uses for upstream MCP servers (plan D8).
module "key_vault" {
  source = "../../../modules/key_vault"

  name                          = local.names.key_vault
  resource_group_name           = local.names.resource_group
  location                      = var.location
  tags                          = local.tags
  tenant_id                     = var.tenant_id
  soft_delete_retention_days    = var.key_vault_soft_delete_retention_days
  purge_protection_enabled      = var.key_vault_purge_protection_enabled
  allowed_ips                   = local.operator_ips
  allowed_subnet_ids            = local.aks_subnet_ids
  secrets_officer_principal_ids = local.operator_object_ids
}

module "audit" {
  source = "../../../modules/audit"

  resource_group_name = local.names.resource_group
  location            = var.location
  tags                = local.tags

  namespace_name                = local.names.event_hubs_namespace
  event_hubs                    = local.names.event_hubs
  event_hubs_sku                = var.event_hubs_sku
  event_hubs_capacity           = var.event_hubs_capacity
  event_hub_retention_days      = var.event_hub_retention_days
  capture_enabled               = var.capture_enabled
  event_hubs_allowed_subnet_ids = concat(local.aks_subnet_ids, local.apim_subnet_ids)
  # Operators read the audit stream from their IPs (sandbox Audit tab); empty when operator access is off.
  event_hubs_allowed_ips          = local.operator_ips
  event_hubs_reader_principal_ids = local.operator_object_ids

  storage_account_name        = local.names.evidence_storage
  outbox_container_name       = local.names.outbox_container
  evidence_container_name     = local.names.evidence_container
  evidence_replication        = var.evidence_replication
  evidence_allowed_subnet_ids = local.aks_subnet_ids
  evidence_retention_days     = var.evidence_retention_days
  evidence_policy_locked      = var.evidence_policy_locked

  # Log pipeline (logging plan L3, L7, L13): log-ingest's own position in each
  # hub, its checkpoints and rejects, evidence clean-up, and operators sending
  # access-change events from grant_access.py.
  consumer_groups = [local.names.log_consumer_group]
  extra_container_names = {
    log_checkpoints = local.names.log_checkpoints_container
    log_quarantine  = local.names.log_quarantine_container
  }
  evidence_delete_after_days     = var.evidence_delete_after_days
  event_hub_sender_principal_ids = { llm_requests = local.operator_object_ids }
}

# Where log-ingest posts rows: a Direct rule into the zone workspace's log tables.
module "log_schema" {
  source = "../../../modules/log_schema"

  table_names = local.zone_names.log_tables
}

module "log_dcr" {
  source = "../../../modules/log_dcr"

  name                = local.names.log_dcr
  resource_group_name = local.names.resource_group
  location            = var.location
  tags                = local.tags
  workspace_id        = local.zone_ids.log_analytics
  tables              = module.log_schema.tables
}

# Only APIM calls the models in normal use (plan D1).
module "openai" {
  source = "../../../modules/openai"

  name                = local.names.openai
  resource_group_name = local.names.resource_group
  location            = var.location
  tags                = local.tags
  deployments         = var.model_deployments
  allowed_ips         = local.operator_ips
  # APIM (direct LLM path) and AKS (mcp-gateway, plan D26).
  allowed_subnet_ids = concat(local.apim_subnet_ids, local.aks_subnet_ids)
  user_principal_ids = local.operator_object_ids
}

module "monitoring" {
  source = "../../../modules/monitoring"

  log_analytics_workspace_id = local.zone_ids.log_analytics
  diagnostic_setting_name    = local.zone_names.diagnostic_setting

  diagnostics = {
    key_vault      = { target_resource_id = module.key_vault.id, log_categories = var.diagnostic_log_categories.key_vault }
    event_hubs     = { target_resource_id = module.audit.namespace_id, log_categories = var.diagnostic_log_categories.event_hubs }
    openai         = { target_resource_id = module.openai.id, log_categories = var.diagnostic_log_categories.openai }
    evidence_blobs = { target_resource_id = "${module.audit.storage_account_id}/blobServices/default", log_categories = var.diagnostic_log_categories.evidence_blobs }
  }

  alert_name_format         = local.names.alert_format
  alert_resource_group_name = local.names.resource_group
  action_group_id           = local.zone_ids.action_group
  tags                      = local.tags

  # Off in DEV (alerts_enabled = false); on by default for other environments.
  alerts = { for key, alert in {
    openai-throttled = {
      scope            = module.openai.id
      description      = "Azure OpenAI throttled more than 5 requests in 5 minutes (quota or tokens-per-minute reached)."
      metric_namespace = "Microsoft.CognitiveServices/accounts"
      metric_name      = "AzureOpenAIRequests"
      aggregation      = "Total"
      threshold        = 5
      dimension        = { name = "StatusCode", values = ["429"] }
    }
    eventhubs-throttled = {
      scope            = module.audit.namespace_id
      description      = "Event Hubs throttled audit writes: throughput units are too few."
      metric_namespace = "Microsoft.EventHub/namespaces"
      metric_name      = "ThrottledRequests"
      aggregation      = "Total"
      threshold        = 0
    }
    eventhubs-servererrors = {
      scope            = module.audit.namespace_id
      description      = "Event Hubs returned server errors; audit events may be waiting in the outbox."
      metric_namespace = "Microsoft.EventHub/namespaces"
      metric_name      = "ServerErrors"
      aggregation      = "Total"
      threshold        = 0
    }
  } : key => alert if var.alerts_enabled }
}
