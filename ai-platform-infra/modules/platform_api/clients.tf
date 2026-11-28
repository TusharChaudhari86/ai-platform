resource "azuread_application_registration" "vdi" {
  count = var.clients.vdi_enabled ? 1 : 0

  display_name     = "AI Platform VDI Client (${var.environment})"
  sign_in_audience = "AzureADMyOrg"
}

# WAM broker redirect for the token helper on the VDI image.
resource "azuread_application_redirect_uris" "vdi" {
  count = var.clients.vdi_enabled ? 1 : 0

  application_id = azuread_application_registration.vdi[0].id
  type           = "PublicClient"
  redirect_uris  = ["ms-appx-web://microsoft.aad.brokerplugin/${azuread_application_registration.vdi[0].client_id}"]
}

resource "azuread_application_registration" "connector" {
  count = var.clients.connector_enabled ? 1 : 0

  display_name     = "AI Platform Claude Connector (${var.environment})"
  sign_in_audience = "AzureADMyOrg"
}

resource "azuread_application_redirect_uris" "connector" {
  count = var.clients.connector_enabled ? 1 : 0

  application_id = azuread_application_registration.connector[0].id
  type           = "Web"
  redirect_uris  = var.clients.connector_redirect_uris
}

locals {
  platform_clients = merge(
    var.clients.vdi_enabled ? { vdi = azuread_application_registration.vdi[0] } : {},
    var.clients.connector_enabled ? { connector = azuread_application_registration.connector[0] } : {},
  )
}

resource "azuread_application_api_access" "clients" {
  for_each = local.platform_clients

  application_id = each.value.id
  api_client_id  = azuread_application_registration.api.client_id
  scope_ids      = [local.scope_ids["mcp.invoke"]]
}

# Platform-owned clients get mcp.invoke without a consent prompt.
resource "azuread_application_pre_authorized" "clients" {
  for_each = local.platform_clients

  application_id       = azuread_application_registration.api.id
  authorized_client_id = each.value.client_id
  permission_ids       = [local.scope_ids["mcp.invoke"]]

  depends_on = [azuread_application_permission_scope.api]
}
