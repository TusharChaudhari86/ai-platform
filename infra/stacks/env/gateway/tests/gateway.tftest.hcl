# Mocked providers: no Azure or Entra sign-in, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_api_management" {
    defaults = {
      gateway_url = "https://apim-aiplat-dev-eus.azure-api.net"
      identity    = [{ type = "SystemAssigned", principal_id = "00000000-0000-0000-0000-0000000000b1", tenant_id = "00000000-0000-0000-0000-000000000002", identity_ids = [] }]
    }
  }

  mock_data "azurerm_subnet" {
    defaults = { address_prefixes = ["10.20.3.0/24"] }
  }
}

mock_provider "azuread" {
  mock_data "azuread_application" {
    defaults = { client_id = "00000000-0000-0000-0000-0000000000c1" }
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
  mcp_servers         = { echo = { backend_url = "http://10.20.0.250" } }
}

run "apis_are_published_on_the_environment_apim" {
  command = plan

  assert {
    condition = (
      output.llm_path == "ai/llm" &&
      output.mcp_paths == { echo = "ai/mcp/echo" } &&
      output.platform_api_uri == "api://aiplat-platform-api-dev"
    )
    error_message = "DEV's paths are /ai/llm and /ai/mcp/<server>."
  }
}

run "apim_identity_gets_only_model_and_audit_rights" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.apim_models.role_definition_name == "Cognitive Services OpenAI User" &&
      endswith(azurerm_role_assignment.apim_models.scope, "/accounts/oai-aiplat-dev-eus") &&
      azurerm_role_assignment.apim_audit.role_definition_name == "Azure Event Hubs Data Sender" &&
      endswith(azurerm_role_assignment.apim_audit.scope, "/eventhubs/evh-llm-requests") &&
      azurerm_role_assignment.apim_audit.principal_id == "00000000-0000-0000-0000-0000000000b1"
    )
    error_message = "APIM's identity calls this environment's model and sends to its LLM audit hub only."
  }
}

run "stub_output_describes_where_the_stand_in_runs" {
  command = plan

  assert {
    condition = (
      output.stub.aks_name == "aks-aiplat-dev-eus" &&
      output.stub.registry_name == "craiplatnonprodeus" &&
      output.stub.apim_subnet_prefix == "10.20.3.0/24" &&
      output.stub.servers["echo"] == "http://10.20.0.250"
    )
    error_message = "deploy-stub.sh gets the cluster, registry, APIM range and backend address from here."
  }
}
