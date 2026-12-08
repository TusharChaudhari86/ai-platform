# What the environment's APIM needs from Azure besides APIM itself: its rights
# on the model and the audit hubs. Everything APIM publishes (APIs, policies,
# loggers, the kill-switch named values) and every Entra object are owned by the
# local admin UI's reconciler (ai-platform/admin-ui), not by Terraform.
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

# APIM's user-assigned identity from the apim stack; it signs the token exchange.
data "azurerm_user_assigned_identity" "apim_token_exchange" {
  name                = local.names.identities.apim
  resource_group_name = local.names.resource_group
}

# APIM from the apim stack; read for its managed identity.
data "azurerm_api_management" "this" {
  name                = local.names.apim
  resource_group_name = local.names.resource_group
}

# Read for its range, which the gateway's and the stand-in's network policies admit.
data "azurerm_subnet" "apim" {
  name                 = local.names.subnets["apim"]
  virtual_network_name = local.names.vnet
  resource_group_name  = local.names.resource_group
}

# APIM calls the models and logs requests with its own identity. A rebuilt APIM
# gets a new identity, and one apply here restores its rights.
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

# MCP edge events go to the MCP audit hub (logging plan L1).
resource "azurerm_role_assignment" "apim_audit_mcp" {
  scope                = local.ids.event_hubs["mcp_exchanges"]
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = data.azurerm_api_management.this.identity[0].principal_id
}
