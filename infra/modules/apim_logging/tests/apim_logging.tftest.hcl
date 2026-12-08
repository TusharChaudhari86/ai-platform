# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  api_management_id         = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ApiManagement/service/apim-test"
  api_management_name       = "apim-test"
  resource_group_name       = "rg-test"
  environment               = "dev"
  event_hubs_namespace_name = "evhns-test"
  event_hub_names           = { llm = "evh-llm-requests", mcp = "evh-mcp-exchanges" }
}

run "one_logger_per_hub_with_managed_identity" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_logger.this["llm"].name == "llm-audit" &&
      azurerm_api_management_logger.this["llm"].eventhub[0].name == "evh-llm-requests" &&
      azurerm_api_management_logger.this["mcp"].eventhub[0].name == "evh-mcp-exchanges" &&
      azurerm_api_management_logger.this["mcp"].eventhub[0].endpoint_uri == "evhns-test.servicebus.windows.net" &&
      azurerm_api_management_logger.this["mcp"].eventhub[0].connection_string == null
    )
    error_message = "Each path logs to its own audit hub with APIM's identity, no connection string."
  }
}

run "fragment_sends_one_typed_event_without_secrets" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "com.aiplat.edge.request.v1") &&
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "/aiplat/dev/apim") &&
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "edgeEventSent") &&
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "logger-id=\"mcp-audit\"") &&
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "logger-id=\"llm-audit\"") &&
      !strcontains(azurerm_api_management_policy_fragment.edge_event.value, "Authorization") &&
      !strcontains(azurerm_api_management_policy_fragment.edge_event.value, "access_token") &&
      !strcontains(azurerm_api_management_policy_fragment.edge_event.value, "\"assertion\"")
    )
    error_message = "One CloudEvent per request; never a token, header or assertion."
  }
}

run "personal_data_off_by_default" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "var logUpn = false;") &&
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "var logIp = false;")
    )
    error_message = "UPN and client IP are off unless turned on."
  }
}

run "personal_data_on_when_asked" {
  command = plan

  variables {
    log_user_upn  = true
    log_client_ip = true
  }

  assert {
    condition = (
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "var logUpn = true;") &&
      strcontains(azurerm_api_management_policy_fragment.edge_event.value, "var logIp = true;")
    )
    error_message = "UPN and client IP follow the flags."
  }
}
