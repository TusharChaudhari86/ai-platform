# LLM path (plan D1): callers send an Entra token to APIM; APIM checks it and
# calls Azure OpenAI with its own identity.

# Audit logger to the event hub, with APIM's own identity (no connection string).
resource "azurerm_api_management_logger" "llm_audit" {
  name                = "llm-audit"
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  buffered            = true

  eventhub {
    name         = var.event_hub_name
    endpoint_uri = "${var.event_hubs_namespace_name}.servicebus.windows.net"
  }
}

resource "azurerm_api_management_backend" "openai" {
  name                = "openai"
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  protocol            = "http"
  url                 = var.backend_url
  description         = "Azure OpenAI for ${var.environment}; called with APIM's managed identity."
}

# /<path>/... is passed through to the backend URL.
resource "azurerm_api_management_api" "llm" {
  name                  = "llm"
  display_name          = "LLM (${var.environment})"
  api_management_name   = var.api_management_name
  resource_group_name   = var.resource_group_name
  revision              = "1"
  path                  = var.path
  protocols             = ["https"]
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "llm" {
  for_each = toset(["POST", "GET"])

  operation_id        = "all-${lower(each.key)}"
  api_name            = azurerm_api_management_api.llm.name
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  display_name        = "${each.key} any path"
  method              = each.key
  url_template        = "/*"
}

resource "azurerm_api_management_api_policy" "llm" {
  api_name            = azurerm_api_management_api.llm.name
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name

  xml_content = templatefile("${path.module}/policies/llm.xml.tftpl", {
    tenant_id             = var.tenant_id
    audience_client_id    = var.audience_client_id
    audience_uri          = var.audience_uri
    tokens_per_minute     = var.tokens_per_minute
    backend_id            = azurerm_api_management_backend.openai.name
    logger_id             = azurerm_api_management_logger.llm_audit.name
    kill_switch_global    = var.kill_switch.global
    kill_switch_blocklist = var.kill_switch.blocklist
  })
}
