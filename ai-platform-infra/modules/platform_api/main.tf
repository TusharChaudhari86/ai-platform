locals {
  id_namespace = "https://aiplat.internal/${var.environment}"

  # Delegated scopes carry permission and tier for user tokens (plan D15).
  scopes = {
    "mcp.invoke"          = "Call MCP tools through the AI platform"
    "llm.invoke.standard" = "Call models through the AI platform at the standard quota"
    "llm.invoke.high"     = "Call models through the AI platform at the high quota"
  }

  # App roles carry permission and tier for app-only tokens; Platform.User gates users.
  roles = {
    "Mcp.Invoke"          = { members = ["Application"], description = "Call MCP tools through the AI platform" }
    "Llm.Invoke.Standard" = { members = ["Application"], description = "Call models at the standard quota" }
    "Llm.Invoke.High"     = { members = ["Application"], description = "Call models at the high quota" }
    "Platform.User"       = { members = ["User"], description = "Use the AI platform" }
  }

  scope_ids = { for value, _ in local.scopes : value => uuidv5("url", "${local.id_namespace}/scope/${value}") }
  role_ids  = { for value, _ in local.roles : value => uuidv5("url", "${local.id_namespace}/role/${value}") }
}

resource "azuread_application_registration" "api" {
  display_name                   = "AI Platform API (${var.environment})"
  sign_in_audience               = "AzureADMyOrg"
  requested_access_token_version = 2
  group_membership_claims        = ["None"]
}

resource "azuread_application_identifier_uri" "api" {
  application_id = azuread_application_registration.api.id
  identifier_uri = var.identifier_uri
}

resource "azuread_application_permission_scope" "api" {
  for_each = local.scopes

  application_id             = azuread_application_registration.api.id
  scope_id                   = local.scope_ids[each.key]
  value                      = each.key
  admin_consent_display_name = each.value
  admin_consent_description  = each.value

  # Admin consent only: a user must never self-grant a scope or a higher tier.
  # Onboarded and platform clients get scopes through pre-authorisation instead.
  type = "Admin"
}

resource "azuread_application_app_role" "api" {
  for_each = local.roles

  application_id       = azuread_application_registration.api.id
  role_id              = local.role_ids[each.key]
  value                = each.key
  display_name         = each.key
  description          = each.value.description
  allowed_member_types = each.value.members
}

# Assignment required: Entra refuses tokens to apps and users never onboarded.
resource "azuread_service_principal" "api" {
  client_id                    = azuread_application_registration.api.client_id
  app_role_assignment_required = true
}

resource "azuread_application_owner" "api" {
  for_each = var.owner_object_ids

  application_id  = azuread_application_registration.api.id
  owner_object_id = each.value
}

# The gateway's managed identity is this application's only credential (no secret).
resource "azuread_application_federated_identity_credential" "gateway" {
  for_each = var.obo_trusted_identities

  application_id = azuread_application_registration.api.id
  display_name   = "mcp-gateway-${each.key}"
  description    = "On-behalf-of exchange by the MCP gateway managed identity in ${each.key}"
  issuer         = "https://login.microsoftonline.com/${var.tenant_id}/v2.0"
  subject        = each.value
  audiences      = ["api://AzureADTokenExchange"]
}
