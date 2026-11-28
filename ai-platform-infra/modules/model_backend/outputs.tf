output "id" {
  description = "Account ID."
  value       = azurerm_cognitive_account.this.id
}

output "endpoint" {
  description = "Account endpoint used as the APIM LLM backend."
  value       = azurerm_cognitive_account.this.endpoint
}

output "deployment_names" {
  description = "Deployed model names."
  value       = sort(keys(azurerm_cognitive_deployment.this))
}
