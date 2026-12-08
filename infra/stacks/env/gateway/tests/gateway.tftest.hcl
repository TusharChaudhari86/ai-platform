# Mocked provider: no Azure sign-in, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_api_management" {
    defaults = {
      id          = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ApiManagement/service/apim-aiplat-dev-eus"
      gateway_url = "https://apim-aiplat-dev-eus.azure-api.net"
      identity    = [{ type = "SystemAssigned", principal_id = "00000000-0000-0000-0000-0000000000b1", tenant_id = "00000000-0000-0000-0000-000000000002", identity_ids = [] }]
    }
  }

  mock_data "azurerm_subnet" {
    defaults = { address_prefixes = ["10.20.3.0/24"] }
  }

  mock_data "azurerm_user_assigned_identity" {
    defaults = {
      client_id    = "00000000-0000-0000-0000-0000000000f1"
      principal_id = "00000000-0000-0000-0000-0000000000f2"
    }
  }
}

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
  mcp_gateway_url     = "http://10.20.0.251"
}

run "apim_identity_gets_only_model_and_audit_rights" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.apim_models.role_definition_name == "Cognitive Services OpenAI User" &&
      endswith(azurerm_role_assignment.apim_models.scope, "/accounts/oai-aiplat-dev-eus") &&
      azurerm_role_assignment.apim_audit.role_definition_name == "Azure Event Hubs Data Sender" &&
      endswith(azurerm_role_assignment.apim_audit.scope, "/eventhubs/evh-llm-requests") &&
      azurerm_role_assignment.apim_audit_mcp.role_definition_name == "Azure Event Hubs Data Sender" &&
      endswith(azurerm_role_assignment.apim_audit_mcp.scope, "/eventhubs/evh-mcp-exchanges") &&
      azurerm_role_assignment.apim_audit.principal_id == "00000000-0000-0000-0000-0000000000b1"
    )
    error_message = "APIM's identity calls this environment's model and sends to its two audit hubs only."
  }
}

run "reconciler_output_names_the_azure_side_and_entra_names" {
  command = plan

  assert {
    condition = (
      output.reconciler.apim.name == "apim-aiplat-dev-eus" &&
      output.reconciler.apim.principal_id == "00000000-0000-0000-0000-0000000000b1" &&
      output.reconciler.apim.token_exchange_identity.client_id == "00000000-0000-0000-0000-0000000000f1" &&
      output.reconciler.apim.token_exchange_identity.principal_id == "00000000-0000-0000-0000-0000000000f2" &&
      output.reconciler.mcp_gateway_url == "http://10.20.0.251" &&
      output.reconciler.event_hubs.llm == "evh-llm-requests" &&
      output.reconciler.event_hubs.mcp == "evh-mcp-exchanges" &&
      output.reconciler.openai_endpoint == "https://oai-aiplat-dev-eus.openai.azure.com" &&
      output.reconciler.entra_names.platform_api_uri == "api://aiplat-platform-api-dev" &&
      output.reconciler.entra_names.mcp_gateway_api_uri == "api://aiplat-mcp-gateway-dev" &&
      output.reconciler.entra_names.res_group_prefix == "RES-AIPLAT-DEV"
    )
    error_message = "The reconciler gets APIM, its identities, the gateway address, the audit hubs, the model endpoint and the Entra naming convention from here."
  }
}

run "stub_and_service_outputs_carry_azure_names_only" {
  command = plan

  assert {
    condition = (
      output.stub.aks_name == "aks-aiplat-dev-eus" &&
      output.stub.registry_name == "craiplatnonprodeus" &&
      output.stub.apim_subnet_prefix == "10.20.3.0/24" &&
      output.service.gateway_url == "http://10.20.0.251" &&
      output.service.key_vault_name == "kv-aiplat-dev-eus" &&
      !contains(keys(output.service), "servers") &&
      !contains(keys(output.service), "gateway_api_client_id")
    )
    error_message = "stub and service describe Azure resources; Entra IDs and routes come from the reconciler's outputs file."
  }
}
