# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  api_management_name = "apim-test"
  resource_group_name = "rg-test"
  environment         = "dev"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
  audience_client_id  = "00000000-0000-0000-0000-0000000000c1"
  audience_uri        = "api://aiplat-platform-api-dev"
  kill_switch         = { global = "kill-switch-global", blocklist = "kill-switch-blocklist" }
  servers = {
    echo   = { backend_url = "http://10.20.0.250" }
    github = { backend_url = "http://10.20.0.251" }
  }
}

run "one_api_per_server_under_ai_mcp" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_api.mcp["echo"].path == "ai/mcp/echo" &&
      azurerm_api_management_api.mcp["github"].path == "ai/mcp/github" &&
      !azurerm_api_management_api.mcp["echo"].subscription_required &&
      azurerm_api_management_backend.mcp["github"].url == "http://10.20.0.251" &&
      length(azurerm_api_management_api_operation.mcp) == 4
    )
    error_message = "Each server gets its own path, backend, and POST and GET operations (plan D14)."
  }
}

run "policy_admits_only_mcp_callers_and_strips_their_token" {
  command = plan

  assert {
    condition = (
      can(regex("(?s){{kill-switch-global}}.*<validate-azure-ad-token.*mcp\\.invoke.*MCP\\.Invoke\\.All.*{{kill-switch-blocklist}}", azurerm_api_management_api_policy.mcp["echo"].xml_content)) &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "blocked.Contains(&quot;echo&quot;)") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<set-header name=\"Authorization\" exists-action=\"delete\" />") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "x-aiplat-caller-id")
    )
    error_message = "Kill switch, token, mcp permission, block list by caller or server; caller passed as headers, token removed."
  }
}

run "rejects_a_bad_server_name" {
  command = plan

  variables {
    servers = { "Echo_Server" = { backend_url = "http://10.20.0.250" } }
  }

  expect_failures = [var.servers]
}
