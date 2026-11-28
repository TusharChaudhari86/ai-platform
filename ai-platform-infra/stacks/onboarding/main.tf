# The gateway root owns the application; this root owns only grants on it.
data "azuread_application" "platform" {
  identifier_uri = var.identifier_uri
}

data "azuread_service_principal" "platform" {
  client_id = data.azuread_application.platform.client_id
}

module "onboarding" {
  source            = "../../modules/app_onboarding"
  environment       = var.environment
  manifests_root    = var.manifests_root
  excluded_app_keys = var.excluded_app_keys
  platform_api = {
    application_id              = data.azuread_application.platform.id
    service_principal_object_id = data.azuread_service_principal.platform.object_id
    scope_ids                   = data.azuread_application.platform.oauth2_permission_scope_ids
    role_ids                    = data.azuread_application.platform.app_role_ids
  }
}
