output "apim" {
  description = "APIM name, gateway URL and managed identities."
  value = {
    name         = module.apim.name
    gateway_url  = module.apim.gateway_url
    principal_id = module.apim.principal_id

    token_exchange_identity = module.apim.token_exchange_identity
  }
}

output "alerts" {
  description = "Alert rule names."
  value       = module.monitoring.alert_names
}
