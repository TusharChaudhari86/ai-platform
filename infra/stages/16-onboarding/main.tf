module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names

  manifest_files = fileset("${path.module}/${var.manifest_dir}", "*.yaml")
  manifests = {
    for f in local.manifest_files :
    trimsuffix(f, ".yaml") => yamldecode(file("${path.module}/${var.manifest_dir}/${f}"))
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
    }
  }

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
      (app.create_registration != (app.client_id != null))
    ])
    error_message = "Each manifest needs a lowercase name, an owner email, and exactly one of client_id or create_registration: true."
  }
}

data "azuread_client_config" "current" {}

# Platform API from stage 11.
data "azuread_application" "platform_api" {
  identifier_uri = local.names.platform_api_uri
}

data "azuread_service_principal" "platform_api" {
  client_id = data.azuread_application.platform_api.client_id
}

# --- DEV fixtures: registrations the platform creates itself ---------------------

resource "azuread_application" "fixture" {
  for_each = { for key, app in local.apps : key => app if app.create_registration }

  display_name     = each.value.name
  sign_in_audience = "AzureADMyOrg"
  owners           = [data.azuread_client_config.current.object_id]
  notes            = "Onboarded through ${var.manifest_dir}/${each.key}.yaml. Owner: ${each.value.owner}."
}

resource "azuread_service_principal" "fixture" {
  for_each = azuread_application.fixture

  client_id = each.value.client_id
  owners    = [data.azuread_client_config.current.object_id]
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
