# MCP path: one APIM API per MCP server (plan D14), each sent to mcp-gateway,
# which captures every exchange, checks policy and calls the server (D7, D8).
# The caller's token ends at APIM; mcp-gateway gets a server token for its own
# Entra API, obtained by APIM without a secret.
locals {
  # Every server gets POST and GET on any path below its API.
  operations = merge([
    for server, _ in var.servers : {
      for method in ["POST", "GET"] : "${server}-${lower(method)}" => { server = server, method = method }
    }
  ]...)
}

resource "azurerm_api_management_backend" "mcp" {
  for_each = var.servers

  name                = "mcp-${each.key}"
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  protocol            = "http"
  url                 = each.value.backend_url
  description         = "mcp-gateway for MCP server ${each.key}, inside the VNet."
}

resource "azurerm_api_management_api" "mcp" {
  for_each = var.servers

  name                  = "mcp-${each.key}"
  display_name          = "MCP ${each.key} (${var.environment})"
  api_management_name   = var.api_management_name
  resource_group_name   = var.resource_group_name
  revision              = "1"
  path                  = "${var.path_prefix}/${each.key}"
  protocols             = ["https"]
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "mcp" {
  for_each = local.operations

  operation_id        = "all-${lower(each.value.method)}"
  api_name            = azurerm_api_management_api.mcp[each.value.server].name
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  display_name        = "${each.value.method} any path"
  method              = each.value.method
  url_template        = "/*"
}

resource "azurerm_api_management_api_policy" "mcp" {
  for_each = var.servers

  api_name            = azurerm_api_management_api.mcp[each.key].name
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name

  xml_content = templatefile("${path.module}/policies/mcp.xml.tftpl", {
    server                = each.key
    tenant_id             = var.tenant_id
    audience_client_id    = var.audience_client_id
    audience_uri          = var.audience_uri
    backend_id            = azurerm_api_management_backend.mcp[each.key].name
    kill_switch_global    = var.kill_switch.global
    kill_switch_blocklist = var.kill_switch.blocklist
    calls_per_minute      = var.calls_per_minute
    token_trace           = var.token_trace
    edge_event_fragment   = var.edge_event_fragment

    forwarder_client_id               = var.token_exchange.forwarder_client_id
    token_exchange_identity_client_id = var.token_exchange.identity_client_id
    gateway_identifier_uri            = var.token_exchange.gateway_identifier_uri
    server_group_ids                  = join(",", lookup(var.server_group_ids, each.key, []))
  })
}
