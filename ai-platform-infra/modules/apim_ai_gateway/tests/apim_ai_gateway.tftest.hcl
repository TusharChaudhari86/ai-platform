mock_provider "azurerm" {}

variables {
  apim = {
    id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-apim/providers/Microsoft.ApiManagement/service/apim-nonprod"
    name                = "apim-nonprod"
    resource_group_name = "rg-apim"
  }
  name_prefix = "aiplat-dev"
  path_prefix = "dev"
  tenant_id   = "00000000-0000-0000-0000-00000000000a"
  audiences   = ["api://00000000-0000-0000-0000-00000000000a/ai-platform-dev", "00000000-0000-0000-0000-000000000a02"]
  mcp         = { backend_url = "https://mcp-gateway.apps.aiplat-nonprod.example.test/ai/mcp" }
  llm = {
    backend_url = "https://oai-aiplat-dev-eus-acme.openai.azure.com/openai"
    audit = {
      eventhub_namespace_fqdn = "evhns-aiplat-dev-eus-acme.servicebus.windows.net"
      eventhub_name           = "llm-audit"
    }
  }
}

run "every_apim_object_is_prefixed" {
  command = plan

  assert {
    condition = alltrue(concat(
      [for nv in azurerm_api_management_named_value.kill : startswith(nv.name, "aiplat-dev-")],
      [azurerm_api_management_api.mcp[0].name == "aiplat-dev-mcp", azurerm_api_management_api.llm[0].name == "aiplat-dev-llm"],
      [startswith(azurerm_api_management_policy_fragment.auth.name, "aiplat-dev-")],
    ))
    error_message = "Every APIM object must carry the aiplat-<env> prefix."
  }

  assert {
    condition     = azurerm_api_management_api.mcp[0].path == "dev/ai/mcp" && !azurerm_api_management_api.mcp[0].subscription_required
    error_message = "MCP API sits under the environment path and relies on Entra, not subscription keys."
  }
}

run "fragment_validates_token_for_both_audiences" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_policy_fragment.auth.value, "<validate-azure-ad-token tenant-id=\"00000000-0000-0000-0000-00000000000a\"") &&
      strcontains(azurerm_api_management_policy_fragment.auth.value, "<audience>00000000-0000-0000-0000-000000000a02</audience>") &&
      strcontains(azurerm_api_management_policy_fragment.auth.value, "{{aiplat-dev-kill-switch}}") &&
      strcontains(azurerm_api_management_policy_fragment.auth.value, "exists-action=\"delete\"")
    )
    error_message = "Fragment must validate Entra tokens, read the kill switch and strip caller identity headers."
  }
}

run "mcp_streams_without_retry_and_limits_users_individually" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.mcp[0].xml_content, "buffer-response=\"false\"") &&
      strcontains(azurerm_api_management_api_policy.mcp[0].xml_content, "counter-key=\"@(\"user:\"") &&
      strcontains(azurerm_api_management_api_policy.mcp[0].xml_content, "resource_metadata") &&
      !strcontains(azurerm_api_management_api_policy.mcp[0].xml_content, "<retry")
    )
    error_message = "MCP policy must stream, rate-limit per user, advertise metadata on 401 and never retry."
  }

  assert {
    condition     = length(azurerm_api_management_api_operation.mcp) == 4 && azurerm_api_management_api_operation.mcp["metadata"].url_template == "/{server}/.well-known/oauth-protected-resource"
    error_message = "One path per server plus the anonymous metadata operation."
  }
}

run "llm_uses_managed_identity_tiers_and_audit" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm[0].xml_content, "<authentication-managed-identity resource=\"https://cognitiveservices.azure.com\" />") &&
      strcontains(azurerm_api_management_api_policy.llm[0].xml_content, "tokens-per-minute=\"100000\"") &&
      strcontains(azurerm_api_management_api_policy.llm[0].xml_content, "tokens-per-minute=\"20000\"") &&
      strcontains(azurerm_api_management_api_policy.llm[0].xml_content, "<log-to-eventhub logger-id=\"aiplat-dev-llm-audit\">")
    )
    error_message = "LLM policy must authenticate with APIM's identity, apply both tiers and log audit events."
  }
}

run "no_unrendered_template_markers" {
  command = plan

  assert {
    condition = alltrue([
      for xml in [azurerm_api_management_policy_fragment.auth.value, azurerm_api_management_api_policy.mcp[0].xml_content, azurerm_api_management_api_policy.llm[0].xml_content] :
      !strcontains(xml, "$${") && !strcontains(xml, "%%{") && !strcontains(xml, "&&") && !strcontains(xml, "&amp;")
    ])
    error_message = "Rendered policies must contain no template markers and no && (escaping differs by policy format)."
  }
}

run "m2_applies_llm_without_cluster" {
  command = plan

  variables {
    mcp = null
  }

  assert {
    condition     = length(azurerm_api_management_api.mcp) == 0 && length(azurerm_api_management_api.llm) == 1
    error_message = "Without an MCP backend only the LLM API is created."
  }
}

run "rejects_foreign_prefix" {
  command = plan

  variables {
    name_prefix = "payments-dev"
  }

  expect_failures = [var.name_prefix]
}
