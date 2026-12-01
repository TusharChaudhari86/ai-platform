# Onboards applications from manifests in Git (plan D2): one YAML file per
# application in environments/<env>/onboarding/.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  environment     = var.environment
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

module "app_onboarding" {
  source = "../../../modules/app_onboarding"

  manifest_dir                = coalesce(var.manifest_dir, "${path.root}/../../../environments/${var.environment}/onboarding")
  platform_api_identifier_uri = module.naming.env.platform_api_uri
  owner_object_ids            = var.operator_object_ids
}
