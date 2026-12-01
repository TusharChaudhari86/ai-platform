# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_user_assigned_identity.token_exchange
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-test"
  }
}

override_resource {
  target          = azurerm_public_ip.apim
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/publicIPAddresses/pip-test"
  }
}

variables {
  name                = "apim-test"
  resource_group_name = "rg-test"
  location            = "eastus"
  public_ip_name      = "pip-test"
  subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-apim"
  publisher_name      = "AI Platform"
  publisher_email     = "team@contoso.com"

  token_exchange_identity_name = "id-test"
}

run "apim_sits_in_its_subnet_with_its_own_ip" {
  command = plan

  assert {
    condition = (
      endswith(azurerm_api_management.this.virtual_network_configuration[0].subnet_id, "/subnets/snet-apim") &&
      azurerm_api_management.this.public_ip_address_id == azurerm_public_ip.apim.id &&
      azurerm_public_ip.apim.sku == "Standard" &&
      azurerm_public_ip.apim.domain_name_label == "apim-test"
    )
    error_message = "APIM is in the given subnet and uses its own Standard public IP."
  }
}

run "secure_defaults" {
  command = plan

  assert {
    condition = (
      azurerm_api_management.this.sku_name == "Premium_1" &&
      azurerm_api_management.this.virtual_network_type == "Internal" &&
      azurerm_api_management.this.min_api_version == "2021-08-01" &&
      azurerm_api_management.this.identity[0].type == "SystemAssigned, UserAssigned"
    )
    error_message = "Defaults: Premium, gateway reachable only from the VNet, old management APIs blocked, managed identities."
  }

  assert {
    condition = (
      !azurerm_api_management.this.security[0].frontend_tls10_enabled &&
      !azurerm_api_management.this.security[0].frontend_tls11_enabled &&
      !azurerm_api_management.this.security[0].backend_tls10_enabled &&
      !azurerm_api_management.this.security[0].triple_des_ciphers_enabled &&
      !azurerm_api_management.this.sign_up[0].enabled
    )
    error_message = "No old TLS or weak ciphers; no portal sign-up."
  }
}

run "cheap_values_are_applied" {
  command = plan

  variables {
    sku_name             = "Developer_1"
    virtual_network_type = "External"
  }

  assert {
    condition     = azurerm_api_management.this.sku_name == "Developer_1" && azurerm_api_management.this.virtual_network_type == "External"
    error_message = "DEV-style values are applied."
  }
}

run "rejects_tiers_that_cannot_join_the_vnet_this_way" {
  command = plan

  variables {
    sku_name = "Consumption_0"
  }

  expect_failures = [var.sku_name]
}

run "rejects_a_bad_publisher_email" {
  command = plan

  variables {
    publisher_email = "not-an-email"
  }

  expect_failures = [var.publisher_email]
}

run "token_exchange_identity_is_attached_to_apim" {
  command = plan

  assert {
    condition = (
      azurerm_user_assigned_identity.token_exchange.name == "id-test" &&
      azurerm_api_management.this.identity[0].identity_ids == toset([azurerm_user_assigned_identity.token_exchange.id])
    )
    error_message = "APIM carries a user-assigned identity for the token exchange; Entra accepts only user-assigned identities as federated credentials."
  }
}
