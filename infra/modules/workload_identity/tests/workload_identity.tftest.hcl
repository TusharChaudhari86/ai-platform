# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_user_assigned_identity.this
  override_during = plan
  values = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-test"
    principal_id = "00000000-0000-0000-0000-0000000000f2"
  }
}

variables {
  name                = "id-test"
  resource_group_name = "rg-test"
  location            = "eastus"
  oidc_issuer_url     = "https://eastus.oic.prod-aks.azure.com/tenant/cluster/"
  namespace           = "mcp-gateway"
  service_account     = "mcp-gateway"
  role_assignments = {
    secrets = { scope = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test", role = "Key Vault Secrets User" }
    audit   = { scope = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.EventHub/namespaces/evhns-test/eventhubs/evh-mcp-exchanges", role = "Azure Event Hubs Data Sender" }
  }
}

run "identity_trusts_only_its_service_account" {
  command = plan

  assert {
    condition = (
      azurerm_user_assigned_identity.this.name == "id-test" &&
      azurerm_federated_identity_credential.this.subject == "system:serviceaccount:mcp-gateway:mcp-gateway" &&
      azurerm_federated_identity_credential.this.issuer == "https://eastus.oic.prod-aks.azure.com/tenant/cluster/" &&
      tolist(azurerm_federated_identity_credential.this.audience) == tolist(["api://AzureADTokenExchange"])
    )
    error_message = "Only the given service account on the given cluster can use the identity."
  }
}

run "identity_gets_exactly_the_listed_rights" {
  command = plan

  assert {
    condition = (
      length(azurerm_role_assignment.this) == 2 &&
      azurerm_role_assignment.this["secrets"].role_definition_name == "Key Vault Secrets User" &&
      endswith(azurerm_role_assignment.this["audit"].scope, "/eventhubs/evh-mcp-exchanges") &&
      azurerm_role_assignment.this["audit"].principal_id == "00000000-0000-0000-0000-0000000000f2"
    )
    error_message = "One role assignment per entry, on its scope, for this identity."
  }
}

run "rejects_a_bad_namespace" {
  command = plan

  variables {
    namespace = "MCP_Gateway"
  }

  expect_failures = [var.namespace]
}
