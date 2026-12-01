# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  api_management_name       = "apim-test"
  resource_group_name       = "rg-test"
  environment               = "dev"
  tenant_id                 = "00000000-0000-0000-0000-000000000002"
  audience_client_id        = "00000000-0000-0000-0000-0000000000c1"
  audience_uri              = "api://aiplat-platform-api-dev"
  kill_switch               = { global = "kill-switch-global", blocklist = "kill-switch-blocklist" }
  backend_url               = "https://oai-test.openai.azure.com/openai"
  event_hubs_namespace_name = "evhns-test"
  event_hub_name            = "evh-llm-requests"
}

run "api_is_https_only_under_ai_llm" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_api.llm.api_management_name == "apim-test" &&
      azurerm_api_management_api.llm.path == "ai/llm" &&
      azurerm_api_management_api.llm.protocols == toset(["https"]) &&
      !azurerm_api_management_api.llm.subscription_required &&
      azurerm_api_management_backend.openai.url == "https://oai-test.openai.azure.com/openai"
    )
    error_message = "HTTPS-only API at /ai/llm; Entra tokens, not subscription keys."
  }
}

run "only_stateless_inference_routes_are_published" {
  command = plan

  assert {
    condition = (
      toset([for o in azurerm_api_management_api_operation.llm : o.url_template]) == toset([
        "/v1/chat/completions",
        "/v1/embeddings",
        "/deployments/{deployment-id}/chat/completions",
        "/deployments/{deployment-id}/embeddings",
      ]) &&
      alltrue([for o in azurerm_api_management_api_operation.llm : o.method == "POST"]) &&
      alltrue([for o in azurerm_api_management_api_operation.llm : !strcontains(o.url_template, "*")])
    )
    error_message = "No wildcard and no GET: files, batches, assistants, threads, vector stores and responses are not reachable through APIM."
  }

  assert {
    condition     = can(regex("(?s)EndsWith\\(&quot;/chat/completions&quot;\\).*body\\[\"store\"\\] = false", azurerm_api_management_api_policy.llm.xml_content))
    error_message = "Chat completions are never stored on the shared account."
  }
}

run "audit_goes_to_the_hub_with_managed_identity" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_logger.llm_audit.eventhub[0].name == "evh-llm-requests" &&
      azurerm_api_management_logger.llm_audit.eventhub[0].endpoint_uri == "evhns-test.servicebus.windows.net" &&
      azurerm_api_management_logger.llm_audit.eventhub[0].connection_string == null
    )
    error_message = "Logger uses the hub endpoint and APIM's identity, no connection string."
  }
}

run "policy_enforces_the_platform_rules_in_order" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<audience>00000000-0000-0000-0000-0000000000c1</audience>") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<audience>api://aiplat-platform-api-dev</audience>") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "tenant-id=\"00000000-0000-0000-0000-000000000002\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "llm.invoke") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "LLM.Invoke.All") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "tokens-per-minute=\"10000\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<authentication-managed-identity resource=\"https://cognitiveservices.azure.com\" />") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "logger-id=\"llm-audit\"")
    )
    error_message = "Token check, permission, token limit, managed identity and audit are all in the policy."
  }

  assert {
    condition     = can(regex("(?s){{kill-switch-global}}.*<validate-azure-ad-token.*{{kill-switch-blocklist}}.*<azure-openai-token-limit.*<authentication-managed-identity", azurerm_api_management_api_policy.llm.xml_content))
    error_message = "Order: kill switch, token, block list, token limit, managed identity."
  }
}

run "token_limit_follows_input" {
  command = plan

  variables {
    tokens_per_minute = 1000
  }

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.llm.xml_content, "tokens-per-minute=\"1000\"")
    error_message = "The limit is in the policy."
  }
}

run "rejects_a_plain_http_backend" {
  command = plan

  variables {
    backend_url = "http://oai-test.openai.azure.com/openai"
  }

  expect_failures = [var.backend_url]
}
