# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_kubernetes_cluster" {
    defaults = { oidc_issuer_url = "https://eastus.oic.prod-aks.azure.com/tenant/cluster/" }
  }

  mock_data "azurerm_api_management" {
    defaults = { identity = [{ type = "SystemAssigned", principal_id = "00000000-0000-0000-0000-0000000000b1", tenant_id = "00000000-0000-0000-0000-000000000002", identity_ids = [] }] }
  }
}

variables {
  subscription_id             = "00000000-0000-0000-0000-000000000001"
  tenant_id                   = "00000000-0000-0000-0000-000000000002"
  environment                 = "dev"
  location                    = "eastus"
  unique_suffix               = "acme"
  tags                        = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  mcp_gateway_namespace       = "mcp-gateway"
  mcp_gateway_service_account = "mcp-gateway"
}

run "mcp_gateway_identity_trusts_only_its_service_account" {
  command = plan

  assert {
    condition = (
      azurerm_user_assigned_identity.mcp_gateway.name == "id-aiplat-dev-eus-mcp-gateway" &&
      azurerm_federated_identity_credential.mcp_gateway.subject == "system:serviceaccount:mcp-gateway:mcp-gateway" &&
      azurerm_federated_identity_credential.mcp_gateway.issuer == "https://eastus.oic.prod-aks.azure.com/tenant/cluster/" &&
      tolist(azurerm_federated_identity_credential.mcp_gateway.audience) == tolist(["api://AzureADTokenExchange"])
    )
    error_message = "Only the mcp-gateway service account on this cluster can use the identity."
  }
}

run "mcp_gateway_gets_exactly_four_rights" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.mcp_gateway["secrets"].role_definition_name == "Key Vault Secrets User" &&
      endswith(azurerm_role_assignment.mcp_gateway["secrets"].scope, "/vaults/kv-aiplat-dev-eus-acme") &&
      azurerm_role_assignment.mcp_gateway["audit"].role_definition_name == "Azure Event Hubs Data Sender" &&
      endswith(azurerm_role_assignment.mcp_gateway["audit"].scope, "/eventhubs/mcp-exchanges") &&
      endswith(azurerm_role_assignment.mcp_gateway["outbox"].scope, "/containers/outbox") &&
      azurerm_role_assignment.mcp_gateway["telemetry"].role_definition_name == "Monitoring Metrics Publisher" &&
      length(azurerm_role_assignment.mcp_gateway) == 4
    )
    error_message = "Read secrets, send to mcp-exchanges only, write the outbox only, publish telemetry."
  }
}

run "apim_calls_models_and_logs_llm_requests" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.apim["models"].role_definition_name == "Cognitive Services OpenAI User" &&
      endswith(azurerm_role_assignment.apim["models"].scope, "/accounts/oai-aiplat-dev-eus-acme") &&
      endswith(azurerm_role_assignment.apim["audit"].scope, "/eventhubs/llm-requests") &&
      azurerm_role_assignment.apim["audit"].principal_id == "00000000-0000-0000-0000-0000000000b1"
    )
    error_message = "APIM's identity calls Azure OpenAI and sends to llm-requests only."
  }
}

run "evidence_is_locked_for_a_year_by_default" {
  command = plan

  assert {
    condition = (
      azurerm_storage_container_immutability_policy.evidence.immutability_period_in_days == 365 &&
      azurerm_storage_container_immutability_policy.evidence.locked &&
      endswith(azurerm_storage_container_immutability_policy.evidence.storage_container_resource_manager_id, "/containers/evidence")
    )
    error_message = "Production default: 365 days, locked."
  }
}

run "dev_uses_a_short_unlocked_policy" {
  command = plan

  variables {
    evidence_retention_days = 1
    evidence_policy_locked  = false
  }

  assert {
    condition     = azurerm_storage_container_immutability_policy.evidence.immutability_period_in_days == 1 && !azurerm_storage_container_immutability_policy.evidence.locked
    error_message = "DEV values are applied."
  }
}

run "rejects_a_bad_namespace" {
  command = plan

  variables {
    mcp_gateway_namespace = "MCP_Gateway"
  }

  expect_failures = [var.mcp_gateway_namespace]
}
