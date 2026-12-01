# The audience of server tokens (diagram steps 4 to 7). Callers never get a
# token for this API themselves: APIM exchanges their platform token for one,
# acting as the platform API (the forwarder), and mcp-gateway accepts nothing
# else.
locals {
  # Users' server tokens (on-behalf-of) carry the scope in `scp`; app callers'
  # server tokens (client credentials, as the forwarder) carry the role.
  scope_value = "mcp.forward"
  role_value  = "MCP.Forward.All"

  # Assigned users' server tokens also carry this role. Entra issues
  # on-behalf-of tokens for this API to unassigned users too ("assignment
  # required" does not stop delegated tokens for an API), so APIM and
  # mcp-gateway refuse a user's server token without it (diagram step 5).
  user_role_value = "MCP.Use"

  scope_id     = uuidv5("url", "${var.identifier_uri}/scope/${local.scope_value}")
  role_id      = uuidv5("url", "${var.identifier_uri}/role/${local.role_value}")
  user_role_id = uuidv5("url", "${var.identifier_uri}/role/${local.user_role_value}")
}

resource "azuread_application" "this" {
  display_name     = var.name
  identifier_uris  = [var.identifier_uri]
  sign_in_audience = "AzureADMyOrg"
  owners           = var.owner_object_ids

  api {
    # v2 tokens: audience is the client ID, issuer ends in /v2.0.
    requested_access_token_version = 2

    oauth2_permission_scope {
      id                         = local.scope_id
      value                      = local.scope_value
      type                       = "Admin"
      admin_consent_display_name = "Forward MCP calls"
      admin_consent_description  = "Forward a signed-in user's MCP calls to mcp-gateway."
      enabled                    = true
    }
  }

  app_role {
    id                   = local.user_role_id
    value                = local.user_role_value
    display_name         = "Use MCP servers"
    description          = "Users who may reach MCP servers through the AI platform."
    allowed_member_types = ["User"]
    enabled              = true
  }

  app_role {
    id                   = local.role_id
    value                = local.role_value
    display_name         = "Forward MCP calls"
    description          = "Forward MCP calls of applications to mcp-gateway."
    allowed_member_types = ["Application"]
    enabled              = true
  }
}

# Assignment required: only assigned apps (the forwarder) get app-only tokens.
resource "azuread_service_principal" "this" {
  client_id                    = azuread_application.this.client_id
  app_role_assignment_required = true
  owners                       = var.owner_object_ids
}

# Users (or groups, with Entra ID P1) who may reach MCP servers.
resource "azuread_app_role_assignment" "user" {
  for_each = toset(var.assigned_principal_object_ids)

  app_role_id         = local.user_role_id
  principal_object_id = each.value
  resource_object_id  = azuread_service_principal.this.object_id
}

# App callers have no user to act for; the forwarder gets the server token as
# itself and names the caller in x-client-app.
resource "azuread_app_role_assignment" "forwarder" {
  app_role_id         = local.role_id
  principal_object_id = var.forwarder.service_principal_object_id
  resource_object_id  = azuread_service_principal.this.object_id
}

# The forwarder may exchange users' tokens without a consent prompt.
resource "azuread_application_pre_authorized" "forwarder" {
  application_id       = azuread_application.this.id
  authorized_client_id = var.forwarder.client_id
  permission_ids       = [local.scope_id]
}

resource "azuread_service_principal_delegated_permission_grant" "forwarder" {
  service_principal_object_id          = var.forwarder.service_principal_object_id
  resource_service_principal_object_id = azuread_service_principal.this.object_id
  claim_values                         = [local.scope_value]
}
