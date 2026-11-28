mock_provider "azurerm" {
  mock_data "azurerm_cognitive_account" {
    defaults = { endpoint = "https://oai-aiplat-dev-eus-acme.openai.azure.com/" }
  }
  mock_data "azurerm_user_assigned_identity" {
    defaults = { principal_id = "00000000-0000-0000-0000-0000000000c5" }
  }
}

mock_provider "azurerm" {
  alias = "apim"

  mock_data "azurerm_api_management" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-apim/providers/Microsoft.ApiManagement/service/apim-nonprod" }
  }
}

mock_provider "azuread" {
  mock_resource "azuread_application_registration" {
    defaults = {
      id        = "/applications/00000000-0000-0000-0000-000000000a01"
      client_id = "00000000-0000-0000-0000-000000000a02"
    }
  }
}

variables {
  environment      = "dev"
  zone             = "nonprod"
  unique_suffix    = "acme"
  tenant_id        = "00000000-0000-0000-0000-00000000000a"
  identifier_uri   = "api://00000000-0000-0000-0000-00000000000a/ai-platform-dev"
  apim             = { name = "apim-nonprod", resource_group_name = "rg-apim" }
  path_prefix      = "dev"
  regions          = ["eastus"]
  owner_object_ids = { onboarding = "00000000-0000-0000-0000-000000000b01" }
}

run "m2_slice_has_llm_only_and_no_gateway_trust" {
  command = plan

  assert {
    condition = (
      length(data.azurerm_user_assigned_identity.gateway) == 0 &&
      module.apim.mcp_api_path == null
    )
    error_message = "Before the cluster exists, only the LLM API is configured and no on-behalf-of trust is created."
  }
}

run "mcp_enabled_trusts_gateway_identity_per_region" {
  command = plan

  variables {
    mcp = { enabled = true, backend_url = "https://mcp-gateway.apps.aiplat-nonprod.example.test/ai/mcp" }
  }

  assert {
    condition = (
      toset(keys(data.azurerm_user_assigned_identity.gateway)) == toset(["eastus"]) &&
      data.azurerm_user_assigned_identity.gateway["eastus"].name == "id-aiplat-dev-mcp-gateway-eus" &&
      module.apim.mcp_api_path == "dev/ai/mcp"
    )
    error_message = "With MCP enabled the gateway identity is trusted and the MCP API exists."
  }
}

run "rejects_enabled_mcp_without_backend" {
  command = plan

  variables {
    mcp = { enabled = true }
  }

  expect_failures = [var.mcp]
}
