output "summary" {
  description = "What this environment's manifests granted."
  value = {
    apps_onboarded        = sort(keys(local.apps))
    apps_excluded         = sort([for key in keys(local.all_apps) : key if contains(var.excluded_app_keys, key)])
    app_role_assignments  = sort(keys(local.app_role_grants))
    pre_authorised_apps   = sort(keys(azuread_application_pre_authorized.app))
    server_roles          = sort([for name, _ in local.vendor_servers : "Server.${name}"])
    downstream_api_access = sort(keys(local.obo_apis))
  }

  precondition {
    condition     = length(local.unknown_server_refs) == 0
    error_message = "Apps reference servers with no manifest in this environment: ${join(", ", local.unknown_server_refs)}."
  }

  precondition {
    condition     = length(local.app_only_obo_refs) == 0
    error_message = "App-only apps cannot use on-behalf-of servers (no user to act for): ${join(", ", local.app_only_obo_refs)}."
  }
}
