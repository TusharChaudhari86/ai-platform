output "apps" {
  description = "Onboarded applications: client ID and granted platform roles."
  value = {
    for key, app in local.apps : key => {
      client_id = app.create_registration ? azuread_application.fixture[key].client_id : app.client_id
      roles     = [for g in local.grants : g.role if g.app == key]
    }
  }
}
