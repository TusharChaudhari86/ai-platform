# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {}

override_resource {
  target          = module.entra_platform_api.azuread_application.platform_api
  override_during = plan
  values          = { client_id = "00000000-0000-0000-0000-0000000000c1" }
}

override_resource {
  target          = module.entra_platform_api.azuread_service_principal.platform_api
  override_during = plan
  values          = { object_id = "00000000-0000-0000-0000-0000000000d1" }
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
  res_groups = {
    LLM = { llm_models = ["gpt-5-mini"] }
    MCP = { mcp_servers = ["echo"] }
    SSO = { sso_apps = ["ai-platform-poc"] }
  }
  platform_resources = { llm_models = ["gpt-5-mini"], mcp_servers = ["echo"] }
}

run "platform_api_carries_the_environment" {
  command = plan

  assert {
    condition     = output.platform_api.identifier_uri == "api://aiplat-platform-api-dev"
    error_message = "The platform API is named for the environment."
  }
}

run "platform_api_forwards_to_the_mcp_gateway_api" {
  command = plan

  assert {
    condition = (
      output.mcp_gateway_api.identifier_uri == "api://aiplat-mcp-gateway-dev" &&
      output.mcp_gateway_api.forwarder_client_id == "00000000-0000-0000-0000-0000000000c1"
    )
    error_message = "The environment's mcp-gateway API trusts the environment's platform API as its only forwarder."
  }
}

run "uat_gets_its_own_platform_api" {
  command = plan

  variables {
    environment = "uat"
  }

  assert {
    condition     = output.platform_api.identifier_uri == "api://aiplat-platform-api-uat" && output.mcp_gateway_api.identifier_uri == "api://aiplat-mcp-gateway-uat"
    error_message = "UAT does not collide with DEV."
  }
}

run "access_groups_are_named_for_the_environment" {
  command = plan

  assert {
    condition = (
      { for k, g in output.res_groups : k => g.display_name } == { LLM = "RES-AIPLAT-DEV-LLM", MCP = "RES-AIPLAT-DEV-MCP", SSO = "RES-AIPLAT-DEV-SSO" } &&
      one(output.res_groups["LLM"].llm_models) == "gpt-5-mini" &&
      one(output.res_groups["MCP"].mcp_servers) == "echo"
    )
    error_message = "Each access group is RES-AIPLAT-<ENV>-<KEY> and carries its grants, for grant-access.py."
  }
}

run "apps_get_one_role_per_offered_model_and_server" {
  command = plan

  assert {
    condition     = toset([for r in module.entra_platform_api.app_role_ids : r]) == toset([for v in ["LLM.Invoke.gpt-5-mini", "MCP.Invoke.echo", "LLM.Invoke.All", "MCP.Invoke.All"] : uuidv5("url", "api://aiplat-platform-api-dev/role/${v}")])
    error_message = "platform_resources becomes one app role per model and MCP server (D25), next to the retired catch-all roles."
  }
}

run "an_access_group_may_grant_only_what_is_offered" {
  command = plan

  variables {
    res_groups = { MCP = { mcp_servers = ["payroll"] } }
  }

  expect_failures = [check.access_groups_grant_offered_resources]
}
