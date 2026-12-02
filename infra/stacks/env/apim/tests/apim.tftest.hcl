# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = module.apim.azurerm_user_assigned_identity.token_exchange
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aiplat-apim-dev-eus"
  }
}

override_resource {
  target          = module.apim.azurerm_public_ip.apim
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/publicIPAddresses/pip-aiplat-apim-dev-eus"
  }
}

override_resource {
  target          = module.apim.azurerm_api_management.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ApiManagement/service/apim-aiplat-dev-eus"
  }
}

variables {
  subscription_id     = "00000000-0000-0000-0000-000000000001"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
  zone                = "nonprod"
  environments        = ["dev", "uat"]
  environment         = "dev"
  location            = "eastus"
  tags                = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  operator_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  operator_ips        = ["203.0.113.10"]
  publisher_name      = "AI Platform"
  publisher_email     = "team@contoso.com"
}

run "apim_belongs_to_the_environment" {
  command = plan

  assert {
    condition = (
      output.apim.name == "apim-aiplat-dev-eus" &&
      output.apim.token_exchange_identity.name == "id-aiplat-apim-dev-eus" &&
      output.alerts == ["alert-aiplat-apim5xx-dev-eus"]
    )
    error_message = "One APIM per environment, with its 5xx alert."
  }
}

run "uat_gets_its_own_apim" {
  command = plan

  variables {
    environment = "uat"
  }

  assert {
    condition     = output.apim.name == "apim-aiplat-uat-eus"
    error_message = "UAT gets its own APIM instance."
  }
}

run "alerts_can_be_turned_off" {
  command = plan

  variables {
    alerts_enabled = false
  }

  assert {
    condition     = length(output.alerts) == 0
    error_message = "alerts_enabled = false creates no alert rules (DEV)."
  }
}
