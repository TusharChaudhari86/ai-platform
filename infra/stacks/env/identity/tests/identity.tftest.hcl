# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {}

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
}

run "platform_api_carries_the_environment" {
  command = plan

  assert {
    condition     = output.platform_api.identifier_uri == "api://aiplat-platform-api-dev"
    error_message = "The platform API is named for the environment."
  }
}

run "uat_gets_its_own_platform_api" {
  command = plan

  variables {
    environment = "uat"
  }

  assert {
    condition     = output.platform_api.identifier_uri == "api://aiplat-platform-api-uat"
    error_message = "UAT does not collide with DEV."
  }
}
