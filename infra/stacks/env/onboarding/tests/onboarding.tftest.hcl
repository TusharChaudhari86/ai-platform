# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {
  mock_data "azuread_group" {
    defaults = { object_id = "00000000-0000-0000-0000-00000000033c" }
  }

  mock_data "azuread_service_principal" {
    defaults = { object_id = "00000000-0000-0000-0000-0000000000e1" }
  }

  mock_data "azuread_application" {
    defaults = {
      client_id = "00000000-0000-0000-0000-0000000000c1"
      app_role_ids = {
        "LLM.Invoke.gpt-5-mini" = "00000000-0000-0000-0000-0000000000d1"
        "MCP.Invoke.echo"       = "00000000-0000-0000-0000-0000000000d2"
      }
      oauth2_permission_scope_ids = {
        "llm.invoke" = "00000000-0000-0000-0000-0000000000f1"
        "mcp.invoke" = "00000000-0000-0000-0000-0000000000f2"
      }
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
  manifest_dir        = "../../../modules/app_onboarding/tests/manifests/good"
  res_groups          = { SSO = { sso_apps = ["fixture-app"] } }
  platform_resources  = { llm_models = ["gpt-5-mini"], mcp_servers = ["echo"] }
}

run "apps_from_manifests_get_their_roles" {
  command = plan

  assert {
    condition = (
      toset(keys(output.apps)) == toset(["fixture-app", "team-app", "worker-app"]) &&
      length(output.apps["fixture-app"].roles) == 0 &&
      tolist(output.apps["team-app"].roles) == tolist(["LLM.Invoke.gpt-5-mini"]) &&
      tolist(output.apps["worker-app"].roles) == tolist(["MCP.Invoke.echo"])
    )
    error_message = "Each background app gets exactly the roles its manifest lists; the SSO frontend gets none."
  }
}

run "test_output_points_at_the_environment" {
  command = plan

  assert {
    condition = (
      output.test.key_vault_name == "kv-aiplat-dev-eus" &&
      output.test.gateway_url == "https://apim-aiplat-dev-eus.azure-api.net" &&
      output.test.platform_api_uri == "api://aiplat-platform-api-dev"
    )
    error_message = "test-app.sh gets the environment's vault, gateway and API URI."
  }
}

run "access_groups_that_grant_an_sso_frontend_may_sign_in" {
  command = plan

  assert {
    condition     = module.res_groups.sso_app_group_ids == { fixture-app = ["00000000-0000-0000-0000-00000000033c"] }
    error_message = "The SSO access group is looked up by name and handed to the onboarding module."
  }
}
