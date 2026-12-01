output "apim" {
  description = "APIM name, gateway URL and managed identity."
  value = {
    name         = module.apim.name
    gateway_url  = module.apim.gateway_url
    principal_id = module.apim.principal_id
  }
}

output "alerts" {
  description = "Alert rule names."
  value       = module.monitoring.alert_names
}
