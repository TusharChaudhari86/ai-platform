# Mocked providers: no Azure or Entra sign-in, nothing created.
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

mock_provider "azuread" {
  mock_data "azuread_application" {
    defaults = {
      id        = "/applications/00000000-0000-0000-0000-0000000000c0"
      client_id = "00000000-0000-0000-0000-0000000000c1"
    }
  }

  mock_data "azuread_group" {
    defaults = { object_id = "00000000-0000-0000-0000-00000000099f" }
  }
}

override_data {
  target = module.res_groups.data.azuread_group.this["MCP"]
  values = { object_id = "00000000-0000-0000-0000-00000000022b" }
}

override_data {
  target = data.azuread_application.mcp_gateway_api
  values = {
    id        = "/applications/00000000-0000-0000-0000-0000000000e0"
    client_id = "00000000-0000-0000-0000-0000000000e1"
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
  res_groups = {
    LLM = { llm_models = ["gpt-5-mini"] }
    MCP = { mcp_servers = ["echo"] }
    SSO = { sso_apps = ["ai-platform-poc"] }
  }
  platform_resources = { llm_models = ["gpt-5-mini"], mcp_servers = ["echo"] }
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
      output.stub.servers["echo"] == "http://10.20.0.250" &&
      output.stub.tenant_id == "00000000-0000-0000-0000-000000000002" &&
      output.stub.gateway_api_client_id == "00000000-0000-0000-0000-0000000000e1" &&
      output.stub.forwarder_client_id == "00000000-0000-0000-0000-0000000000c1"
    )
    error_message = "deploy-stub.sh gets the cluster, registry, APIM range, backend address and what the stand-in checks on tokens from here."
  }
}

run "platform_api_trusts_only_apims_identity" {
  command = plan

  assert {
    condition = (
      azuread_application_federated_identity_credential.apim_token_exchange.application_id == "/applications/00000000-0000-0000-0000-0000000000c0" &&
      azuread_application_federated_identity_credential.apim_token_exchange.display_name == "apim-token-exchange" &&
      azuread_application_federated_identity_credential.apim_token_exchange.issuer == "https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0" &&
      azuread_application_federated_identity_credential.apim_token_exchange.subject == "00000000-0000-0000-0000-0000000000f2" &&
      one(azuread_application_federated_identity_credential.apim_token_exchange.audiences) == "api://AzureADTokenExchange"
    )
    error_message = "The platform API's only extra credential is APIM's user-assigned identity (subject = its object ID); no secret."
  }
}

run "mcp_server_tokens_are_for_this_environments_gateway" {
  command = plan

  assert {
    condition = (
      output.mcp_gateway_api_uri == "api://aiplat-mcp-gateway-dev" &&
      output.test.apim_name == "apim-aiplat-dev-eus" &&
      output.test.gateway_api_client_id == "00000000-0000-0000-0000-0000000000e1" &&
      output.test.mcp_calls_per_minute == 60 &&
      strcontains(module.mcp_api.policies["echo"], "api://aiplat-mcp-gateway-dev/.default") &&
      strcontains(module.mcp_api.policies["echo"], "client-id=\"00000000-0000-0000-0000-0000000000f1\"") &&
      strcontains(module.mcp_api.policies["echo"], "{ \"client_id\", \"00000000-0000-0000-0000-0000000000c1\" }")
    )
    error_message = "APIM signs with its own identity as this environment's platform API, for this environment's gateway API."
  }
}

run "apim_lets_users_reach_only_what_their_access_groups_grant" {
  command = plan

  assert {
    condition = (
      strcontains(module.mcp_api.policies["echo"], "var allowed = &quot;00000000-0000-0000-0000-00000000022b&quot;.Split(',');") &&
      output.stub.server_group_ids == { echo = ["00000000-0000-0000-0000-00000000022b"] } &&
      output.test.res_groups == { LLM = "RES-AIPLAT-DEV-LLM", MCP = "RES-AIPLAT-DEV-MCP", SSO = "RES-AIPLAT-DEV-SSO" }
    )
    error_message = "The access groups are looked up by name; APIM and the stand-in get, per server, the groups that grant it."
  }
}

run "a_published_server_must_be_offered_to_apps" {
  command = plan

  variables {
    mcp_servers = { echo = { backend_url = "http://10.20.0.250" }, github = { backend_url = "http://10.20.0.251" } }
  }

  expect_failures = [check.published_servers_are_offered]
}

run "servers_without_a_backend_and_llm_go_through_the_governance_gateway" {
  command = plan

  variables {
    mcp_gateway_url    = "http://10.20.0.251"
    mcp_servers        = { echo = { backend_url = "http://10.20.0.250" }, platform-tools = {} }
    platform_resources = { llm_models = ["gpt-5-mini"], mcp_servers = ["echo", "platform-tools"] }
  }

  assert {
    condition = (
      output.stub.servers == { echo = "http://10.20.0.250", platform-tools = "http://10.20.0.251/mcp/platform-tools" } &&
      keys(output.service.servers) == ["platform-tools"] &&
      output.service.gateway_url == "http://10.20.0.251" &&
      output.service.mcp_hub == "evh-mcp-exchanges"
    )
    error_message = "platform-tools goes to <gateway>/mcp/platform-tools; the service output lists only gatewayed servers."
  }
}

run "a_gatewayed_server_needs_a_gateway" {
  command = plan

  variables {
    mcp_servers        = { platform-tools = {} }
    platform_resources = { llm_models = ["gpt-5-mini"], mcp_servers = ["platform-tools"] }
    res_groups         = { MCP = { mcp_servers = ["platform-tools"] } }
  }

  expect_failures = [check.gatewayed_servers_have_a_gateway]
}

run "edge_events_on_both_apis" {
  command = plan

  assert {
    condition = (
      module.apim_logging.fragment_id == "aiplat-edge-event" &&
      module.apim_logging.logger_names == { llm = "llm-audit", mcp = "mcp-audit" } &&
      endswith(azurerm_role_assignment.apim_audit_mcp.scope, "/eventhubs/evh-mcp-exchanges")
    )
    error_message = "APIM sends edge events to both audit hubs with its identity."
  }
}
