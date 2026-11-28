mock_provider "azurerm" {}

variables {
  name                = "oai-aiplat-dev-eus-acme"
  location            = "eastus"
  resource_group_name = "rg-aiplat-dev-core-eus"
  deployments = {
    "gpt-chat" = { model_name = "gpt-4o", model_version = "2024-11-20", capacity = 50 }
  }
  invokers         = { apim = "00000000-0000-0000-0000-0000000000c1" }
  private_endpoint = { subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s" }
  tags             = { owner = "ai-platform" }
}

run "account_accepts_only_entra_over_private_link" {
  command = plan

  assert {
    condition = (
      !azurerm_cognitive_account.this.local_auth_enabled &&
      !azurerm_cognitive_account.this.public_network_access_enabled &&
      azurerm_cognitive_account.this.custom_subdomain_name == "oai-aiplat-dev-eus-acme"
    )
    error_message = "Model account must disable keys and public access and have a custom subdomain."
  }

  assert {
    condition     = keys(azurerm_role_assignment.invokers) == ["apim"] && azurerm_cognitive_deployment.this["gpt-chat"].sku[0].name == "GlobalStandard"
    error_message = "Only the listed invoker gets access; deployments default to GlobalStandard."
  }
}
