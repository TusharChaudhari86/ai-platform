# Edge events (logging plan L4): one CloudEvent per APIM request, built by one
# policy fragment that the LLM and MCP policies include at every exit, and sent
# with APIM's managed identity (no connection string) to the hub of the path.
#
# The fragment reads variables the policies set: edgeApi (llm or mcp),
# edgeServer, edgeDeny ("<rule>|<status>" before each return-response, which
# ends the pipeline so neither outbound nor on-error runs), edgeError,
# edgePhase (outbound or error), authzAllow, and jwt, model, isStream,
# remainingTokens, tokenResponse, serverToken where set. It never logs a token
# or a body other than the model's usage block, and sends once per request.

locals {
  loggers = { llm = "llm-audit", mcp = "mcp-audit" }
}

resource "azurerm_api_management_logger" "this" {
  for_each = local.loggers

  name                = each.value
  api_management_name = var.api_management_name
  resource_group_name = var.resource_group_name
  buffered            = true

  eventhub {
    name         = var.event_hub_names[each.key]
    endpoint_uri = "${var.event_hubs_namespace_name}.servicebus.windows.net"
  }
}

resource "azurerm_api_management_policy_fragment" "edge_event" {
  api_management_id = var.api_management_id
  name              = "aiplat-edge-event"
  description       = "Sends the request's edge event (logging plan L4) once; include at every exit."
  format            = "xml"

  value = templatefile("${path.module}/policies/edge_event.xml.tftpl", {
    llm_logger = azurerm_api_management_logger.this["llm"].name
    mcp_logger = azurerm_api_management_logger.this["mcp"].name
    builder = templatefile("${path.module}/policies/edge_event_builder.cs.tftpl", {
      environment   = var.environment
      log_user_upn  = var.log_user_upn
      log_client_ip = var.log_client_ip
    })
  })
}
