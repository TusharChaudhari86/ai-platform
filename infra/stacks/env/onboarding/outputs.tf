output "apps" {
  description = "Onboarded applications: client ID and granted platform roles."
  value       = module.app_onboarding.apps
}

output "test" {
  description = "What test-app.sh needs to prove an onboarded app can use the platform."
  value = {
    key_vault_name   = module.naming.env.key_vault
    gateway_url      = "https://${module.naming.env.apim}.azure-api.net"
    platform_api_uri = module.naming.env.platform_api_uri
  }
}
