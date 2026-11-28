mock_provider "azurerm" {}

variables {
  name                = "id-aiplat-dev-mcp-gateway-eus"
  location            = "eastus"
  resource_group_name = "rg-aiplat-dev-core-eus"
  federation = {
    issuer_url      = "https://oidc.example.test/abc/"
    namespace       = "aiplat-dev"
    service_account = "mcp-gateway"
  }
  role_assignments = {
    vault = { scope = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.KeyVault/vaults/kv", role_definition_name = "Key Vault Secrets User" }
  }
  tags = { owner = "ai-platform" }
}

run "federated_to_exactly_one_service_account" {
  command = plan

  assert {
    condition = (
      azurerm_federated_identity_credential.service_account.subject == "system:serviceaccount:aiplat-dev:mcp-gateway" &&
      azurerm_federated_identity_credential.service_account.audience == tolist(["api://AzureADTokenExchange"])
    )
    error_message = "Identity must trust only the named service account with the token exchange audience."
  }
}

run "rejects_plain_http_issuer" {
  command = plan

  variables {
    federation = { issuer_url = "http://oidc.example.test/", namespace = "a", service_account = "b" }
  }

  expect_failures = [var.federation]
}
