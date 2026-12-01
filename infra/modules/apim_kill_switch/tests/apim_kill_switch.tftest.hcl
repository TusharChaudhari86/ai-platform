# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  api_management_name = "apim-test"
  resource_group_name = "rg-test"
}

run "switch_starts_off_with_an_empty_blocklist" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_named_value.global.value == "false" &&
      azurerm_api_management_named_value.blocklist.value == "none" &&
      output.named_values == { global = "kill-switch-global", blocklist = "kill-switch-blocklist" }
    )
    error_message = "The platform starts switched on, with nobody blocked."
  }
}
