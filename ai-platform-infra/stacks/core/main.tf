module "names" {
  source        = "../../modules/naming"
  zone          = var.zone
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  zone_names = module.names.zone
  env_names  = module.names.env
  rg         = local.env_names.rg_core
}

data "azurerm_subnet" "private_endpoints" {
  name                 = local.zone_names.subnet_private
  virtual_network_name = local.zone_names.spoke_vnet
  resource_group_name  = local.zone_names.rg_landing
}

data "azurerm_log_analytics_workspace" "landing" {
  count = var.log_analytics_workspace_id == null ? 1 : 0

  name                = local.zone_names.log_analytics
  resource_group_name = local.zone_names.rg_landing
}

locals {
  workspace_id = coalesce(var.log_analytics_workspace_id, try(data.azurerm_log_analytics_workspace.landing[0].id, null))
}

module "key_vault" {
  source                     = "../../modules/key_vault"
  name                       = local.env_names.key_vault
  location                   = var.location
  resource_group_name        = local.rg
  tenant_id                  = var.tenant_id
  sku_name                   = var.key_vault_sku
  private_endpoint           = { subnet_id = data.azurerm_subnet.private_endpoints.id, dns_zone_id = var.private_dns_zone_ids.vault }
  log_analytics_workspace_id = local.workspace_id
  tags                       = var.tags
}

module "audit" {
  source              = "../../modules/audit"
  names               = local.env_names
  location            = var.location
  resource_group_name = local.rg
  processing_units    = var.audit.processing_units
  hubs                = { mcp_partitions = var.audit.mcp_partitions }
  evidence = {
    retention_days = var.audit.evidence_retention_days
    locked         = var.audit.evidence_locked
  }
  storage_network_mode = var.audit.storage_network_mode
  llm_audit_senders    = { apim = var.apim_principal_id }
  private_endpoint = {
    subnet_id            = data.azurerm_subnet.private_endpoints.id
    eventhub_dns_zone_id = var.private_dns_zone_ids.eventhub
    blob_dns_zone_id     = var.private_dns_zone_ids.blob
  }
  log_analytics_workspace_id = local.workspace_id
  tags                       = var.tags
}

module "models" {
  source                     = "../../modules/model_backend"
  name                       = local.env_names.model_account
  location                   = var.location
  resource_group_name        = local.rg
  kind                       = var.models.kind
  deployments                = var.models.deployments
  invokers                   = { apim = var.apim_principal_id }
  private_endpoint           = { subnet_id = data.azurerm_subnet.private_endpoints.id, dns_zone_id = var.private_dns_zone_ids.openai }
  log_analytics_workspace_id = local.workspace_id
  tags                       = var.tags
}
