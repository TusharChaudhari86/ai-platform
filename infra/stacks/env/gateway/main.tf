# What the environment's APIM publishes: the LLM API and one API per MCP
# server, the kill switch they check, and APIM's own rights on the model and
# the audit hub.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  environment     = var.environment
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

locals {
  names = module.naming.env
  ids   = module.naming.ids.env
}

# Platform API registration from the identity stack; tokens must be issued for it.
data "azuread_application" "platform_api" {
  identifier_uri = local.names.platform_api_uri
}

# APIM from the apim stack; read for its managed identity.
data "azurerm_api_management" "this" {
  name                = local.names.apim
  resource_group_name = local.names.resource_group
}

# Read for its range, which the stand-in's network policy admits.
data "azurerm_subnet" "apim" {
  name                 = local.names.subnets["apim"]
  virtual_network_name = local.names.vnet
  resource_group_name  = local.names.resource_group
}

# APIM calls the models and logs LLM requests with its own identity. Kept next
# to the APIs: a rebuilt APIM gets a new identity, and one apply here restores both.
resource "azurerm_role_assignment" "apim_models" {
  scope                = local.ids.openai
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = data.azurerm_api_management.this.identity[0].principal_id
}

resource "azurerm_role_assignment" "apim_audit" {
  scope                = local.ids.event_hubs["llm_requests"]
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = data.azurerm_api_management.this.identity[0].principal_id
}

module "kill_switch" {
  source = "../../../modules/apim_kill_switch"

  api_management_name = local.names.apim
  resource_group_name = local.names.resource_group
}

module "llm_api" {
  source = "../../../modules/apim_llm_api"

  api_management_name       = local.names.apim
  resource_group_name       = local.names.resource_group
  environment               = var.environment
  tenant_id                 = var.tenant_id
  audience_client_id        = data.azuread_application.platform_api.client_id
  audience_uri              = local.names.platform_api_uri
  kill_switch               = module.kill_switch.named_values
  backend_url               = "https://${local.names.openai}.openai.azure.com/openai"
  event_hubs_namespace_name = local.names.event_hubs_namespace
  event_hub_name            = local.names.event_hubs["llm_requests"]
  tokens_per_minute         = var.llm_tokens_per_minute
}

module "mcp_api" {
  source = "../../../modules/apim_mcp_api"

  api_management_name = local.names.apim
  resource_group_name = local.names.resource_group
  environment         = var.environment
  tenant_id           = var.tenant_id
  audience_client_id  = data.azuread_application.platform_api.client_id
  audience_uri        = local.names.platform_api_uri
  kill_switch         = module.kill_switch.named_values
  servers             = var.mcp_servers
}
