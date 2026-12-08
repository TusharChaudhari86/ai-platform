output "apps" {
  description = "Onboarded applications: client ID, granted platform roles (background apps only), for SSO frontends the delegated scopes consented, owner and kind."
  value = {
    for key, app in local.apps : key => {
      client_id  = app.create_registration ? azuread_application.fixture[key].client_id : app.client_id
      roles      = sort([for g in local.offered_grants : g.role if g.app == key])
      sso_scopes = contains(keys(local.sso_apps), key) ? app.scopes : []
      # For log dashboards (logging plan L6): who owns the app and what kind it is.
      owner = app.owner
      kind  = contains(keys(local.sso_apps), key) ? "sso-frontend" : "background"
    }
  }
}
