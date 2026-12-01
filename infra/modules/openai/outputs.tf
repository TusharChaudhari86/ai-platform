output "id" {
  description = "Azure OpenAI account ID."
  value       = azurerm_cognitive_account.openai.id
}

output "name" {
  description = "Azure OpenAI account name."
  value       = azurerm_cognitive_account.openai.name
}

output "endpoint" {
  description = "Azure OpenAI endpoint."
  value       = azurerm_cognitive_account.openai.endpoint
}

output "deployments" {
  description = "Deployment names."
  value       = keys(azurerm_cognitive_deployment.this)
}
