mock_provider "azurerm" {}

variables {
  name                = "kvaiplatdeveusacme"
  location            = "eastus"
  resource_group_name = "rg-aiplat-dev-core-eus"
  tenant_id           = "00000000-0000-0000-0000-00000000000a"
  private_endpoint    = { subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s" }
  secret_readers      = { ingest = "00000000-0000-0000-0000-0000000000b1" }
  tags                = { owner = "ai-platform" }
}

run "vault_is_private_rbac_and_purge_protected" {
  command = plan

  assert {
    condition = (
      azurerm_key_vault.this.rbac_authorization_enabled &&
      azurerm_key_vault.this.purge_protection_enabled &&
      !azurerm_key_vault.this.public_network_access_enabled &&
      azurerm_key_vault.this.network_acls[0].default_action == "Deny"
    )
    error_message = "Vault must use RBAC, purge protection and no public access."
  }

  assert {
    condition     = azurerm_role_assignment.secret_readers["ingest"].role_definition_name == "Key Vault Secrets User"
    error_message = "Readers get only Key Vault Secrets User."
  }
}
