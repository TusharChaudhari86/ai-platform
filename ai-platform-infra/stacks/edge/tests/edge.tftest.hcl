mock_provider "azurerm" {}

mock_provider "azurerm" {
  alias = "apim"

  mock_data "azurerm_api_management" {
    defaults = {
      id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-apim/providers/Microsoft.ApiManagement/service/apim-nonprod"
      location    = "eastus"
      gateway_url = "https://apim-nonprod.azure-api.net"
    }
  }
}

variables {
  zone                 = "nonprod"
  unique_suffix        = "acme"
  apim                 = { name = "apim-nonprod", resource_group_name = "rg-apim" }
  route_patterns       = ["/dev/ai/mcp/*", "/uat/ai/mcp/*"]
  custom_domain        = { host_name = "mcp-nonprod.example.test" }
  allowed_source_cidrs = ["160.79.104.0/21"]
  tags                 = { owner = "ai-platform" }
}

run "apim_mode_links_privately_to_apim_gateway" {
  command = plan

  assert {
    condition = (
      local.origins.apim.host_name == "apim-nonprod.azure-api.net" &&
      local.origins.apim.target_type == "Gateway" &&
      module.names.zone.rg_edge == "rg-aiplat-nonprod-edge"
    )
    error_message = "APIM mode must link to the APIM gateway in the zone's edge resource group."
  }
}

run "application_gateway_mode_requires_gateway_details" {
  command = plan

  variables {
    origin_mode = "application_gateway"
  }

  expect_failures = [var.application_gateway]
}
