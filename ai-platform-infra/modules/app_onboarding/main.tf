locals {
  app_files    = fileset(var.manifests_root, "apps/${var.environment}/*.yaml")
  server_files = fileset(var.manifests_root, "servers/${var.environment}/*.yaml")

  all_apps = { for f in local.app_files : trimsuffix(basename(f), ".yaml") => yamldecode(file("${var.manifests_root}/${f}")) }
  servers  = { for f in local.server_files : trimsuffix(basename(f), ".yaml") => yamldecode(file("${var.manifests_root}/${f}")) }

  apps = { for key, app in local.all_apps : key => app if app.enabled && !contains(var.excluded_app_keys, key) }

  tier_suffix = { standard = "Standard", high = "High" }

  # App-only apps carry permission and tier in app roles (plan D15).
  app_role_grants = merge({}, [
    for key, app in local.apps : {
      for role in concat(
        app.access.mcp ? ["Mcp.Invoke"] : [],
        app.access.llm == "none" ? [] : ["Llm.Invoke.${local.tier_suffix[app.access.llm]}"],
      ) : "${key}|${role}" => { app = key, role = role }
    } if app.token_type == "app_only"
  ]...)

  # Delegated apps are pre-authorised for exactly the scopes their manifest grants.
  delegated_scopes = {
    for key, app in local.apps : key => concat(
      app.access.mcp ? ["mcp.invoke"] : [],
      app.access.llm == "none" ? [] : ["llm.invoke.${app.access.llm}"],
    ) if app.token_type == "delegated"
  }

  vendor_servers = { for name, s in local.servers : name => s if s.credential.type == "vendor_token" }
  obo_servers    = { for name, s in local.servers : name => s if s.credential.type == "on_behalf_of" }

  # One API permission entry per downstream API, with every scope any server needs.
  obo_apis = {
    for api in distinct([for s in values(local.obo_servers) : s.credential.api_client_id]) :
    api => distinct(flatten([for s in values(local.obo_servers) : s.credential.scopes if s.credential.api_client_id == api]))
  }

  unknown_server_refs = flatten([
    for key, app in local.apps : [for server in app.mcp_servers : "${key} -> ${server}" if !contains(keys(local.servers), server)]
  ])

  app_only_obo_refs = flatten([
    for key, app in local.apps : [for server in app.mcp_servers : "${key} -> ${server}" if app.token_type == "app_only" && contains(keys(local.obo_servers), server)]
  ])
}

data "azuread_service_principal" "app" {
  for_each = local.apps

  client_id = each.value.client_id
}

resource "azuread_app_role_assignment" "app" {
  for_each = local.app_role_grants

  app_role_id         = var.platform_api.role_ids[each.value.role]
  principal_object_id = data.azuread_service_principal.app[each.value.app].object_id
  resource_object_id  = var.platform_api.service_principal_object_id
}

resource "azuread_application_pre_authorized" "app" {
  for_each = { for key, scopes in local.delegated_scopes : key => scopes if length(scopes) > 0 }

  application_id       = var.platform_api.application_id
  authorized_client_id = local.apps[each.key].client_id
  permission_ids       = [for scope in each.value : var.platform_api.scope_ids[scope]]
}

# Users need this role, granted by SailPoint through a RES group, to use a
# server reached with a shared vendor token. The ID never changes.
resource "azuread_application_app_role" "server" {
  for_each = local.vendor_servers

  application_id       = var.platform_api.application_id
  role_id              = uuidv5("url", "https://aiplat.internal/${var.environment}/server/${each.key}")
  value                = "Server.${each.key}"
  display_name         = each.value.entitlement_role_display_name
  description          = "Use the ${each.key} MCP server through the AI platform"
  allowed_member_types = ["User"]
}

data "azuread_service_principal" "downstream" {
  for_each = local.obo_apis

  client_id = each.key
}

# Delegated permissions the gateway exchanges user tokens for. Admin consent is
# granted by the identity team, not here.
resource "azuread_application_api_access" "downstream" {
  for_each = local.obo_apis

  application_id = var.platform_api.application_id
  api_client_id  = each.key
  scope_ids      = [for scope in each.value : data.azuread_service_principal.downstream[each.key].oauth2_permission_scope_ids[scope]]
}
