module "names" {
  source   = "../../modules/naming"
  for_each = toset(var.regions)

  zone          = var.zone
  environment   = var.environment
  location      = each.key
  unique_suffix = var.unique_suffix
}

locals {
  primary = module.names[var.regions[0]].env
}

data "azurerm_api_management" "this" {
  provider = azurerm.apim

  name                = var.apim.name
  resource_group_name = var.apim.resource_group_name
}

# v1 serves models from the primary region; a backend pool across regions is
# phase 2 (plan §5 Azure OpenAI row).
data "azurerm_cognitive_account" "primary" {
  name                = local.primary.model_account
  resource_group_name = local.primary.rg_core
}

data "azurerm_user_assigned_identity" "gateway" {
  for_each = var.mcp.enabled ? toset(var.regions) : toset([])

  name                = module.names[each.key].env.gateway_identity
  resource_group_name = module.names[each.key].env.rg_core
}

module "platform_api" {
  source                 = "../../modules/platform_api"
  environment            = var.environment
  tenant_id              = var.tenant_id
  identifier_uri         = var.identifier_uri
  owner_object_ids       = var.owner_object_ids
  obo_trusted_identities = { for region, identity in data.azurerm_user_assigned_identity.gateway : region => identity.principal_id }
  clients                = var.clients
}

module "apim" {
  source = "../../modules/apim_ai_gateway"

  providers = {
    azurerm = azurerm.apim
  }

  apim = {
    id                  = data.azurerm_api_management.this.id
    name                = var.apim.name
    resource_group_name = var.apim.resource_group_name
  }
  name_prefix = local.primary.apim_prefix
  path_prefix = var.path_prefix
  tenant_id   = var.tenant_id
  audiences   = [module.platform_api.identifier_uri, module.platform_api.client_id]

  mcp = var.mcp.enabled ? {
    backend_url           = var.mcp.backend_url
    user_calls_per_minute = var.mcp.user_calls_per_minute
    app_calls_per_minute  = var.mcp.app_calls_per_minute
  } : null

  llm = {
    backend_url                = "${trimsuffix(data.azurerm_cognitive_account.primary.endpoint, "/")}/openai"
    standard_tokens_per_minute = var.llm.standard_tokens_per_minute
    high_tokens_per_minute     = var.llm.high_tokens_per_minute
    audit = {
      eventhub_namespace_fqdn = "${local.primary.eventhub_namespace}.servicebus.windows.net"
      eventhub_name           = local.primary.hub_llm
    }
  }
}
