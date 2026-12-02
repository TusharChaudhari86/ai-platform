# Onboarding from manifests (plan D2): each YAML file describes one application;
# this module grants what it asks for as app roles on the platform API.
locals {
  manifest_files = fileset(var.manifest_dir, "*.yaml")
  manifests = {
    for f in local.manifest_files :
    trimsuffix(f, ".yaml") => yamldecode(file("${var.manifest_dir}/${f}"))
  }

  # Normalised view of each manifest.
  apps = {
    for key, m in local.manifests : key => {
      name                = m.name
      owner               = m.owner
      create_registration = try(m.create_registration, false)
      client_id           = try(m.client_id, null)
      llm                 = try(m.llm, false)
      mcp_servers         = try(m.mcp_servers, [])
      sso_redirect_uris   = try(m.sso_redirect_uris, [])
      # Delegated scopes an SSO frontend asks for on behalf of its users;
      # they mirror the app roles (plan D15).
      scopes = concat(
        try(m.llm, false) ? ["llm.invoke"] : [],
        length(try(m.mcp_servers, [])) > 0 ? ["mcp.invoke"] : [],
      )
    }
  }

  sso_apps = { for key, app in local.apps : key => app if length(app.sso_redirect_uris) > 0 }

  # One assignment per app and platform role it needs.
  grants = merge([
    for key, app in local.apps : merge(
      app.llm ? { "${key}/LLM.Invoke.All" = { app = key, role = "LLM.Invoke.All" } } : {},
      length(app.mcp_servers) > 0 ? { "${key}/MCP.Invoke.All" = { app = key, role = "MCP.Invoke.All" } } : {},
    )
  ]...)
}

# Every manifest must be complete before anything is granted.
check "manifests_are_valid" {
  assert {
    condition = alltrue([
      for key, app in local.apps :
      can(regex("^[a-z][a-z0-9-]{2,60}$", app.name)) &&
      can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", app.owner)) &&
      (app.create_registration != (app.client_id != null)) &&
      alltrue([for uri in app.sso_redirect_uris : can(regex("^(https://|http://localhost[:/])", uri))])
    ])
    error_message = "Each manifest needs a lowercase name, an owner email, exactly one of client_id or create_registration: true, and sso_redirect_uris that are https:// or http://localhost."
  }
}

data "azuread_application" "platform_api" {
  identifier_uri = var.platform_api_identifier_uri
}

data "azuread_service_principal" "platform_api" {
  client_id = data.azuread_application.platform_api.client_id
}

# --- Test fixtures: registrations the platform creates itself --------------------

resource "azuread_application" "fixture" {
  for_each = { for key, app in local.apps : key => app if app.create_registration }

  display_name     = each.value.name
  sign_in_audience = "AzureADMyOrg"
  owners           = var.owner_object_ids
  notes            = "Onboarded through manifest ${each.key}.yaml. Owner: ${each.value.owner}."

  # SSO frontend: signs users in (authorization code) and asks for the
  # platform scopes on their behalf.
  dynamic "web" {
    for_each = length(each.value.sso_redirect_uris) > 0 ? [each.value.sso_redirect_uris] : []

    content {
      redirect_uris = web.value
    }
  }

  dynamic "required_resource_access" {
    for_each = length(each.value.sso_redirect_uris) > 0 ? [each.value.scopes] : []

    content {
      resource_app_id = data.azuread_application.platform_api.client_id

      dynamic "resource_access" {
        for_each = required_resource_access.value

        content {
          id   = data.azuread_application.platform_api.oauth2_permission_scope_ids[resource_access.value]
          type = "Scope"
        }
      }
    }
  }
}

resource "azuread_service_principal" "fixture" {
  for_each = azuread_application.fixture

  client_id = each.value.client_id
  owners    = var.owner_object_ids

  # SSO frontend: only members of the access groups that grant it may sign in.
  app_role_assignment_required = contains(keys(local.sso_apps), each.key)
}

# --- Applications that bring their own registration -------------------------------

data "azuread_service_principal" "existing" {
  for_each = { for key, app in local.apps : key => app if !app.create_registration }

  client_id = each.value.client_id
}

locals {
  app_sp_object_ids = merge(
    { for key, sp in azuread_service_principal.fixture : key => sp.object_id },
    { for key, sp in data.azuread_service_principal.existing : key => sp.object_id },
  )
}

# --- Grants: app roles on the platform API (plan D15) -----------------------------

resource "azuread_app_role_assignment" "grant" {
  for_each = local.grants

  app_role_id         = data.azuread_application.platform_api.app_role_ids[each.value.role]
  principal_object_id = local.app_sp_object_ids[each.value.app]
  resource_object_id  = data.azuread_service_principal.platform_api.object_id
}

# --- SSO frontends: admin consent for the delegated scopes ------------------------
# Users signing in through the frontend are not asked to consent. Apps that bring
# their own registration add the redirect URIs and API permissions there.

resource "azuread_service_principal_delegated_permission_grant" "sso" {
  for_each = local.sso_apps

  service_principal_object_id          = local.app_sp_object_ids[each.key]
  resource_service_principal_object_id = data.azuread_service_principal.platform_api.object_id
  claim_values                         = each.value.scopes
}

# --- SSO frontends: who may sign in -----------------------------------------------
# The access groups (RES) that grant a frontend are assigned to it (default
# access). Frontends the platform registers require assignment; apps that bring
# their own registration set "assignment required" on their side.

locals {
  sso_group_assignments = merge([
    for app, ids in var.sso_group_ids : { for id in ids : "${app}/${id}" => { app = app, group = id } }
  ]...)
}

resource "azuread_app_role_assignment" "sso_group" {
  for_each = local.sso_group_assignments

  app_role_id         = "00000000-0000-0000-0000-000000000000"
  principal_object_id = each.value.group
  resource_object_id  = local.app_sp_object_ids[each.value.app]

  lifecycle {
    precondition {
      condition     = contains(keys(local.sso_apps), each.value.app)
      error_message = "Access group grants SSO app '${each.value.app}', which has no manifest with sso_redirect_uris."
    }
  }
}
