# LLM path (plans D1, D26): callers send an Entra token to APIM; APIM checks it
# and either sends the call to mcp-gateway with a server token (gateway set) or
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
  url                 = var.gateway == null ? var.backend_url : var.gateway.url
  description         = var.gateway == null ? "Azure OpenAI for ${var.environment}; called with APIM's managed identity." : "mcp-gateway for ${var.environment}; it calls Azure OpenAI with its own identity."
}

# /<path>/<route> is passed to the backend URL, for the routes listed below only.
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

# Only stateless inference routes are published. APIM calls the backend with its
# own identity, which every caller shares, so anything stateful on the account
# (files, batches, assistants, threads, vector stores, stored responses) would
# be readable across callers. Those routes are simply not exposed: APIM answers
# 404 for any path or method not listed here.
locals {
  operations = {
    chat-completions-v1         = { url_template = "/v1/chat/completions", display_name = "Chat completions (v1)" }
    embeddings-v1               = { url_template = "/v1/embeddings", display_name = "Embeddings (v1)" }
    chat-completions-deployment = { url_template = "/deployments/{deployment-id}/chat/completions", display_name = "Chat completions (by deployment)" }
    embeddings-deployment       = { url_template = "/deployments/{deployment-id}/embeddings", display_name = "Embeddings (by deployment)" }
  }
}

resource "azurerm_api_management_api_operation" "llm" {
  for_each = local.operations

  operation_id        = each.key
  api_name            = azurerm_api_management_api.llm.name
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  display_name        = each.value.display_name
  method              = "POST"
  url_template        = each.value.url_template

  dynamic "template_parameter" {
    for_each = strcontains(each.value.url_template, "{deployment-id}") ? ["deployment-id"] : []

    content {
      name     = template_parameter.value
      type     = "string"
      required = true
    }
  }
}

# "model|group" pairs between semicolons, for example ";gpt-5-mini|<id>;": the
# policy looks for ";<model>|<group in the token>;". Model names cannot hold
# either separator (validated here and in the policy).
locals {
  model_grants = ";${join("", flatten([
    for model in sort(keys(var.model_group_ids)) : [for id in var.model_group_ids[model] : "${model}|${id};"]
  ]))}"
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
    model_grants          = local.model_grants
    via_gateway           = var.gateway != null
    token_trace           = var.token_trace
    # Token exchange, used only with a gateway (same as the MCP path).
    forwarder_client_id               = try(var.gateway.forwarder_client_id, "")
    token_exchange_identity_client_id = try(var.gateway.identity_client_id, "")
    gateway_identifier_uri            = try(var.gateway.gateway_identifier_uri, "")
  })
}
