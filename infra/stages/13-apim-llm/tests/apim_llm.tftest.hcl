# Mocked providers: no Azure or Entra sign-in, nothing created.
mock_provider "azurerm" {}

mock_provider "azuread" {
  mock_data "azuread_application" {
    defaults = { client_id = "00000000-0000-0000-0000-0000000000c1" }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
  tenant_id       = "00000000-0000-0000-0000-000000000002"
  environment     = "dev"
  location        = "eastus"
  unique_suffix   = "acme"
  tags            = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
}

run "api_lives_on_the_zone_apim_under_ai_llm" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_api.llm.api_management_name == "apim-aiplat-nonprod-eus-acme" &&
      azurerm_api_management_api.llm.path == "ai/llm" &&
      azurerm_api_management_api.llm.protocols == toset(["https"]) &&
      !azurerm_api_management_api.llm.subscription_required
    )
    error_message = "HTTPS-only API at /ai/llm; Entra tokens, not subscription keys."
  }
}

run "backend_is_the_environment_model_account" {
  command = plan

  assert {
    condition     = azurerm_api_management_backend.openai.url == "https://oai-aiplat-dev-eus-acme.openai.azure.com/openai"
    error_message = "Backend is this environment's Azure OpenAI account."
  }
}

run "audit_goes_to_llm_requests_with_managed_identity" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_logger.llm_audit.eventhub[0].name == "llm-requests" &&
      azurerm_api_management_logger.llm_audit.eventhub[0].endpoint_uri == "evhns-aiplat-dev-eus-acme.servicebus.windows.net" &&
      azurerm_api_management_logger.llm_audit.eventhub[0].connection_string == null
    )
    error_message = "Logger uses the hub endpoint and APIM's identity, no connection string."
  }
}

run "policy_enforces_the_platform_rules_in_order" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "{{kill-switch-global}}") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<audience>00000000-0000-0000-0000-0000000000c1</audience>") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "tenant-id=\"00000000-0000-0000-0000-000000000002\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "llm.invoke") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "LLM.Invoke.All") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "{{kill-switch-blocklist}}") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "tokens-per-minute=\"10000\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<authentication-managed-identity resource=\"https://cognitiveservices.azure.com\" />") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "logger-id=\"llm-audit\"")
    )
    error_message = "Kill switch, token check, block list, token limit, managed identity and audit are all in the policy."
  }

  assert {
    condition = can(regex("(?s){{kill-switch-global}}.*<validate-azure-ad-token.*{{kill-switch-blocklist}}.*<azure-openai-token-limit.*<authentication-managed-identity", azurerm_api_management_api_policy.llm.xml_content))
    error_message = "Order: kill switch, token, block list, token limit, managed identity."
  }
}

run "dev_limit_is_applied" {
  command = plan

  variables {
    llm_tokens_per_minute = 1000
  }

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.llm.xml_content, "tokens-per-minute=\"1000\"")
    error_message = "DEV limit is in the policy."
  }
}
