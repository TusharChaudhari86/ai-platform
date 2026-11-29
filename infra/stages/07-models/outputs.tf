output "openai" {
  description = "Account name, ID, endpoint and deployment names."
  value = {
    name        = azurerm_cognitive_account.openai.name
    id          = azurerm_cognitive_account.openai.id
    endpoint    = azurerm_cognitive_account.openai.endpoint
    deployments = keys(azurerm_cognitive_deployment.this)
  }
}
