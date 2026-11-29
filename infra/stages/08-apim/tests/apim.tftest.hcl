# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-apim"
    }
  }
}

override_resource {
  target          = azurerm_public_ip.apim
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-nonprod-shared-eus/providers/Microsoft.Network/publicIPAddresses/pip-aiplat-nonprod-eus-apim"
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
  tenant_id       = "00000000-0000-0000-0000-000000000002"
  environment     = "dev"
  location        = "eastus"
  unique_suffix   = "acme"
  tags            = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  publisher_name  = "AI Platform"
  publisher_email = "team@example.com"
}

run "apim_is_shared_by_the_zone" {
  command = plan

  assert {
    condition = (
      azurerm_api_management.this.name == "apim-aiplat-nonprod-eus-acme" &&
      azurerm_api_management.this.resource_group_name == "rg-aiplat-nonprod-shared-eus" &&
      azurerm_api_management.this.tags["env"] == "nonprod"
    )
    error_message = "One APIM per zone, in the shared group (plan D4, D16)."
  }
}

run "apim_sits_in_the_apim_subnet_with_its_own_ip" {
  command = plan

  assert {
    condition = (
      endswith(azurerm_api_management.this.virtual_network_configuration[0].subnet_id, "/subnets/snet-apim") &&
      azurerm_api_management.this.public_ip_address_id == azurerm_public_ip.apim.id &&
      azurerm_public_ip.apim.sku == "Standard" &&
      azurerm_public_ip.apim.domain_name_label == "apim-aiplat-nonprod-eus-acme"
    )
    error_message = "APIM is in snet-apim and uses its own Standard public IP."
  }
}

run "secure_defaults" {
  command = plan

  assert {
    condition = (
      azurerm_api_management.this.sku_name == "Premium_1" &&
      azurerm_api_management.this.virtual_network_type == "Internal" &&
      azurerm_api_management.this.min_api_version == "2021-08-01" &&
      azurerm_api_management.this.identity[0].type == "SystemAssigned"
    )
    error_message = "Defaults: Premium, gateway reachable only from the VNet, old management APIs blocked, managed identity."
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

run "dev_values_are_cheapest" {
  command = plan

  variables {
    apim_sku_name             = "Developer_1"
    apim_virtual_network_type = "External"
  }

  assert {
    condition     = azurerm_api_management.this.sku_name == "Developer_1" && azurerm_api_management.this.virtual_network_type == "External"
    error_message = "DEV values are applied."
  }
}

run "rejects_tiers_that_cannot_join_the_vnet_this_way" {
  command = plan

  variables {
    apim_sku_name = "Consumption_0"
  }

  expect_failures = [var.apim_sku_name]
}

run "rejects_a_bad_publisher_email" {
  command = plan

  variables {
    publisher_email = "not-an-email"
  }

  expect_failures = [var.publisher_email]
}
