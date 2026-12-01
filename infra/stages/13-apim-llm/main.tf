module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  apim  = { name = local.names.apim, resource_group_name = local.names.rg_shared }
}

# Platform API registration from stage 11; tokens must be issued for it.
data "azuread_application" "platform_api" {
  identifier_uri = local.names.platform_api_uri
}

# --- Kill switch (plan D13): shared with the MCP API in stage 14 ----------------

resource "azurerm_api_management_named_value" "kill_switch_global" {
  name                = "kill-switch-global"
  display_name        = "kill-switch-global"
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name
  value               = "false"

  # Flipped by operators in an emergency, not by Terraform.
  lifecycle {
    ignore_changes = [value]
  }
}

resource "azurerm_api_management_named_value" "kill_switch_blocklist" {
  name                = "kill-switch-blocklist"
  display_name        = "kill-switch-blocklist"
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name
  value               = "none"

  lifecycle {
    ignore_changes = [value]
  }
}

# --- Audit logger to the llm-requests hub, with APIM's own identity --------------

resource "azurerm_api_management_logger" "llm_audit" {
  name                = "llm-audit"
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name
  buffered            = true

  eventhub {
    name         = local.names.event_hubs["llm_requests"]
    endpoint_uri = "${local.names.event_hubs_namespace}.servicebus.windows.net"
  }
}

# --- Backend: Azure OpenAI ------------------------------------------------------

resource "azurerm_api_management_backend" "openai" {
  name                = "openai"
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name
  protocol            = "http"
  url                 = "https://${local.names.openai}.openai.azure.com/openai"
  description         = "Azure OpenAI for ${var.environment}; called with APIM's managed identity."
}

# --- API: /ai/llm/... is passed through to /openai/... ---------------------------

resource "azurerm_api_management_api" "llm" {
  name                  = "llm"
  display_name          = "LLM (${var.environment})"
  api_management_name   = local.apim.name
  resource_group_name   = local.apim.resource_group_name
  revision              = "1"
  path                  = "ai/llm"
  protocols             = ["https"]
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "llm" {
  for_each = toset(["POST", "GET"])

  operation_id        = "all-${lower(each.key)}"
  api_name            = azurerm_api_management_api.llm.name
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name
  display_name        = "${each.key} any path"
  method              = each.key
  url_template        = "/*"
}

resource "azurerm_api_management_api_policy" "llm" {
  api_name            = azurerm_api_management_api.llm.name
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name

  xml_content = templatefile("${path.module}/policies/llm.xml.tftpl", {
    tenant_id          = var.tenant_id
    audience_client_id = data.azuread_application.platform_api.client_id
    audience_uri       = local.names.platform_api_uri
    tokens_per_minute  = var.llm_tokens_per_minute
    backend_id         = azurerm_api_management_backend.openai.name
    logger_id          = azurerm_api_management_logger.llm_audit.name
  })

  depends_on = [
    azurerm_api_management_named_value.kill_switch_global,
    azurerm_api_management_named_value.kill_switch_blocklist,
  ]
}
