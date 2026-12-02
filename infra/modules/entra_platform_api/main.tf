locals {
  # Delegated scopes (user tokens, `scp` claim) and app roles (app tokens,
  # `roles` claim), plan D15. Entra rejects a scope and a role whose values
  # differ only by case, so roles carry the `.All` suffix used for application
  # permissions. IDs are derived from the names so they never change.
  scopes = {
    "llm.invoke" = { name = "Call LLMs", description = "Call language models through the AI platform." }
    "mcp.invoke" = { name = "Call MCP tools", description = "Call MCP tools through the AI platform." }
  }
  app_roles = {
    "LLM.Invoke.All" = { name = "Call LLMs", description = "Applications that may call language models through the AI platform." }
    "MCP.Invoke.All" = { name = "Call MCP tools", description = "Applications that may call MCP tools through the AI platform." }
  }
  scope_ids    = { for k, _ in local.scopes : k => uuidv5("url", "${var.identifier_uri}/scope/${k}") }
  app_role_ids = { for k, _ in local.app_roles : k => uuidv5("url", "${var.identifier_uri}/role/${k}") }

  # Well-known application ID of the Azure CLI.
  azure_cli_client_id = "04b07795-8ddb-461a-bbee-02f9e1bf7b46"
}

# --- Platform API: what every caller asks a token for ---------------------------

resource "azuread_application" "platform_api" {
  display_name     = var.platform_api_name
  identifier_uris  = [var.identifier_uri]
  sign_in_audience = "AzureADMyOrg"
  owners           = var.owner_object_ids

  # Access groups in the `groups` claim; APIM decides per model and MCP server.
  group_membership_claims = var.group_membership_claims

  api {
    requested_access_token_version = 2

    dynamic "oauth2_permission_scope" {
      for_each = local.scopes

      content {
        id                         = local.scope_ids[oauth2_permission_scope.key]
        value                      = oauth2_permission_scope.key
        type                       = "User"
        admin_consent_display_name = oauth2_permission_scope.value.name
        admin_consent_description  = oauth2_permission_scope.value.description
        user_consent_display_name  = oauth2_permission_scope.value.name
        user_consent_description   = oauth2_permission_scope.value.description
        enabled                    = true
      }
    }
  }

  dynamic "app_role" {
    for_each = local.app_roles

    content {
      id                   = local.app_role_ids[app_role.key]
      value                = app_role.key
      display_name         = app_role.value.name
      description          = app_role.value.description
      allowed_member_types = ["Application"]
      enabled              = true
    }
  }
}

# Only users and apps assigned to the platform API get a token for it.
resource "azuread_service_principal" "platform_api" {
  client_id                    = azuread_application.platform_api.client_id
  app_role_assignment_required = true
  owners                       = var.owner_object_ids
}

# Default access for the listed users or groups.
resource "azuread_app_role_assignment" "user" {
  for_each = toset(var.assigned_principal_object_ids)

  app_role_id         = "00000000-0000-0000-0000-000000000000"
  principal_object_id = each.value
  resource_object_id  = azuread_service_principal.platform_api.object_id
}

# Access groups: their members may get a platform token; which models and MCP
# servers they reach is decided by APIM from the `groups` claim.
resource "azuread_app_role_assignment" "group" {
  for_each = var.assigned_group_ids

  app_role_id         = "00000000-0000-0000-0000-000000000000"
  principal_object_id = each.value
  resource_object_id  = azuread_service_principal.platform_api.object_id
}

# --- VDI client: developer tools sign users in and ask for the scopes ----------

resource "azuread_application" "vdi_client" {
  display_name                   = var.vdi_client_name
  sign_in_audience               = "AzureADMyOrg"
  fallback_public_client_enabled = true
  owners                         = var.owner_object_ids

  # Public client: no secret. Tools sign in through the browser or device code.
  public_client {
    redirect_uris = ["http://localhost"]
  }

  required_resource_access {
    resource_app_id = azuread_application.platform_api.client_id

    dynamic "resource_access" {
      for_each = local.scope_ids

      content {
        id   = resource_access.value
        type = "Scope"
      }
    }
  }
}

resource "azuread_service_principal" "vdi_client" {
  client_id = azuread_application.vdi_client.client_id
  owners    = var.owner_object_ids
}

# Admin consent for the VDI client, so users never see a consent prompt.
resource "azuread_service_principal_delegated_permission_grant" "vdi_client" {
  service_principal_object_id          = azuread_service_principal.vdi_client.object_id
  resource_service_principal_object_id = azuread_service_principal.platform_api.object_id
  claim_values                         = keys(local.scopes)
}

# --- Optional: test with the Azure CLI -------------------------------------------

resource "azuread_application_pre_authorized" "azure_cli" {
  count = var.preauthorize_azure_cli ? 1 : 0

  application_id       = azuread_application.platform_api.id
  authorized_client_id = local.azure_cli_client_id
  permission_ids       = values(local.scope_ids)
}
