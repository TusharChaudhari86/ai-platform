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

  # Servers without their own backend go through the governance gateway.
  mcp_servers = {
    for name, s in var.mcp_servers : name => { backend_url = coalesce(s.backend_url, "${coalesce(var.mcp_gateway_url, "http://unset")}/mcp/${name}") }
  }
  token_exchange = {
    forwarder_client_id    = data.azuread_application.platform_api.client_id
    identity_client_id     = data.azurerm_user_assigned_identity.apim_token_exchange.client_id
    gateway_identifier_uri = local.names.mcp_gateway_api_uri
  }
}

# Platform API registration from the identity stack; tokens must be issued for it.
data "azuread_application" "platform_api" {
  identifier_uri = local.names.platform_api_uri
}

# mcp-gateway API registration from the identity stack; server tokens are issued for it.
data "azuread_application" "mcp_gateway_api" {
  identifier_uri = local.names.mcp_gateway_api_uri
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

# MCP edge events go to the MCP audit hub (logging plan L1).
resource "azurerm_role_assignment" "apim_audit_mcp" {
  scope                = local.ids.event_hubs["mcp_exchanges"]
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = data.azurerm_api_management.this.identity[0].principal_id
}

# One edge event per request on both APIs (logging plan L4).
module "apim_logging" {
  source = "../../../modules/apim_logging"

  api_management_id         = data.azurerm_api_management.this.id
  api_management_name       = local.names.apim
  resource_group_name       = local.names.resource_group
  environment               = var.environment
  event_hubs_namespace_name = local.names.event_hubs_namespace
  event_hub_names           = { llm = local.names.event_hubs["llm_requests"], mcp = local.names.event_hubs["mcp_exchanges"] }
  log_user_upn              = var.log_user_upn
  log_client_ip             = var.log_client_ip

  depends_on = [azurerm_role_assignment.apim_audit, azurerm_role_assignment.apim_audit_mcp]
}

# The LLM logger moved from the LLM API module to apim_logging.
moved {
  from = module.llm_api.azurerm_api_management_logger.llm_audit
  to   = module.apim_logging.azurerm_api_management_logger.this["llm"]
}

# The platform API trusts APIM's identity instead of holding a secret: APIM
# presents a token of that identity as the client assertion when it exchanges
# a caller's token for a server token.
resource "azuread_application_federated_identity_credential" "apim_token_exchange" {
  application_id = data.azuread_application.platform_api.id
  display_name   = local.names.token_exchange_credential
  description    = "APIM ${local.names.apim} exchanges callers' tokens for mcp-gateway tokens."
  audiences      = ["api://AzureADTokenExchange"]
  issuer         = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
  subject        = data.azurerm_user_assigned_identity.apim_token_exchange.principal_id
}

# Access groups (RES) from the identity stack, looked up by name: which groups
# grant which models and MCP servers comes from access.tfvars.
module "res_groups" {
  source = "../../../modules/res_groups"

  create      = false
  name_prefix = local.names.res_group_prefix
  groups      = var.res_groups
}

module "kill_switch" {
  source = "../../../modules/apim_kill_switch"

  api_management_name = local.names.apim
  resource_group_name = local.names.resource_group
}

module "llm_api" {
  source = "../../../modules/apim_llm_api"

  api_management_name = local.names.apim
  resource_group_name = local.names.resource_group
  environment         = var.environment
  tenant_id           = var.tenant_id
  audience_client_id  = data.azuread_application.platform_api.client_id
  audience_uri        = local.names.platform_api_uri
  kill_switch         = module.kill_switch.named_values
  backend_url         = "https://${local.names.openai}.openai.azure.com/openai"
  edge_event_fragment = module.apim_logging.fragment_id
  tokens_per_minute   = var.llm_tokens_per_minute
  model_group_ids     = module.res_groups.llm_model_group_ids
  gateway             = var.mcp_gateway_url == null ? null : merge(local.token_exchange, { url = "${var.mcp_gateway_url}/llm/openai" })
  token_trace         = var.token_trace

  # The policy signs exchanges with the credential; it must exist first.
  depends_on = [azuread_application_federated_identity_credential.apim_token_exchange]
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
  servers             = local.mcp_servers
  server_group_ids    = module.res_groups.mcp_server_group_ids
  calls_per_minute    = var.mcp_calls_per_minute
  token_exchange      = local.token_exchange
  token_trace         = var.token_trace
  edge_event_fragment = module.apim_logging.fragment_id

  # The policy signs exchanges with the credential; it must exist first.
  depends_on = [azuread_application_federated_identity_credential.apim_token_exchange]
}

# A server without its own backend needs the governance gateway.
check "gatewayed_servers_have_a_gateway" {
  assert {
    condition     = var.mcp_gateway_url != null || alltrue([for s in values(var.mcp_servers) : s.backend_url != null])
    error_message = "An MCP server in gateway.tfvars has no backend_url and mcp_gateway_url is not set."
  }
}

# Apps reach an MCP server only with its role MCP.Invoke.<server>, which exists
# only for servers listed in platform_resources (access.tfvars).
check "published_servers_are_offered" {
  assert {
    condition     = alltrue([for name in keys(var.mcp_servers) : contains(var.platform_resources.mcp_servers, name)])
    error_message = "An MCP server in gateway.tfvars is missing from platform_resources.mcp_servers in access.tfvars."
  }
}
