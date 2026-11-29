resource "azurerm_api_management_backend" "mcp" {
  count = var.mcp == null ? 0 : 1

  name                = "${var.name_prefix}-mcp"
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  protocol            = "http"
  url                 = var.mcp.backend_url
  description         = "MCP gateway on AKS"
}

resource "azurerm_api_management_api" "mcp" {
  count = var.mcp == null ? 0 : 1

  name                  = "${var.name_prefix}-mcp"
  api_management_name   = var.apim.name
  resource_group_name   = var.apim.resource_group_name
  revision              = var.revision
  display_name          = "AI Platform MCP (${var.name_prefix})"
  path                  = "${local.base_path}/mcp"
  protocols             = ["https"]
  api_type              = "http"
  subscription_required = false
}

locals {
  # One path per MCP server (plan D14). The metadata operation is anonymous.
  mcp_operations = {
    invoke   = { method = "POST", template = "/{server}" }
    stream   = { method = "GET", template = "/{server}" }
    close    = { method = "DELETE", template = "/{server}" }
    metadata = { method = "GET", template = "/{server}/.well-known/oauth-protected-resource" }
  }
}

resource "azurerm_api_management_api_operation" "mcp" {
  for_each = var.mcp == null ? {} : local.mcp_operations

  operation_id        = each.key
  api_name            = azurerm_api_management_api.mcp[0].name
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  display_name        = "MCP ${each.key}"
  method              = each.value.method
  url_template        = each.value.template

  template_parameter {
    name     = "server"
    required = true
    type     = "string"
  }
}

resource "azurerm_api_management_api_policy" "mcp" {
  count = var.mcp == null ? 0 : 1

  api_name            = azurerm_api_management_api.mcp[0].name
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  xml_content = templatefile("${path.module}/policies/mcp-api.xml.tftpl", {
    fragment_id        = local.fragment_id
    backend_id         = azurerm_api_management_backend.mcp[0].name
    metadata_operation = "metadata"
    user_calls         = var.mcp.user_calls_per_minute
    app_calls          = var.mcp.app_calls_per_minute
    timeout            = var.mcp.timeout_seconds
    api_path           = "${local.base_path}/mcp"
  })

  depends_on = [azurerm_api_management_policy_fragment.auth, azurerm_api_management_api_operation.mcp]
}
