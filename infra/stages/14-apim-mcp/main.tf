module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  apim  = { name = local.names.apim, resource_group_name = local.names.rg_shared }

  # Every server gets POST and GET on any path below /ai/mcp/<server>.
  operations = merge([
    for server, _ in var.mcp_servers : {
      for method in ["POST", "GET"] : "${server}-${lower(method)}" => { server = server, method = method }
    }
  ]...)
}

data "azuread_application" "platform_api" {
  identifier_uri = local.names.platform_api_uri
}

resource "azurerm_api_management_backend" "mcp" {
  for_each = var.mcp_servers

  name                = "mcp-${each.key}"
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name
  protocol            = "http"
  url                 = each.value.backend_url
  description         = "mcp-gateway for MCP server ${each.key}, inside the VNet."
}

# One API per MCP server (plan D14).
resource "azurerm_api_management_api" "mcp" {
  for_each = var.mcp_servers

  name                  = "mcp-${each.key}"
  display_name          = "MCP ${each.key} (${var.environment})"
  api_management_name   = local.apim.name
  resource_group_name   = local.apim.resource_group_name
  revision              = "1"
  path                  = "ai/mcp/${each.key}"
  protocols             = ["https"]
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "mcp" {
  for_each = local.operations

  operation_id        = "all-${lower(each.value.method)}"
  api_name            = azurerm_api_management_api.mcp[each.value.server].name
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name
  display_name        = "${each.value.method} any path"
  method              = each.value.method
  url_template        = "/*"
}

# The policy refers to the kill-switch named values from stage 13 by name;
# APIM rejects the policy if stage 13 has not been applied.
resource "azurerm_api_management_api_policy" "mcp" {
  for_each = var.mcp_servers

  api_name            = azurerm_api_management_api.mcp[each.key].name
  api_management_name = local.apim.name
  resource_group_name = local.apim.resource_group_name

  xml_content = templatefile("${path.module}/policies/mcp.xml.tftpl", {
    server             = each.key
    tenant_id          = var.tenant_id
    audience_client_id = data.azuread_application.platform_api.client_id
    audience_uri       = local.names.platform_api_uri
    backend_id         = azurerm_api_management_backend.mcp[each.key].name
  })
}
