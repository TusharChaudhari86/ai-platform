# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {
  mock_data "azuread_client_config" {
    defaults = { object_id = "00000000-0000-0000-0000-0000000000a1" }
  }

  mock_data "azuread_service_principal" {
    defaults = { object_id = "00000000-0000-0000-0000-0000000000e1" }
  }

  mock_data "azuread_application" {
    defaults = {
      client_id = "00000000-0000-0000-0000-0000000000c1"
      app_role_ids = {
        "LLM.Invoke.All" = "00000000-0000-0000-0000-0000000000d1"
        "MCP.Invoke.All" = "00000000-0000-0000-0000-0000000000d2"
      }
    }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
  tenant_id       = "00000000-0000-0000-0000-000000000002"
  environment     = "dev"
  location        = "eastus"
  unique_suffix   = "acme"
  tags            = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  manifest_dir    = "tests/manifests/good"
}

run "fixtures_are_registered_and_real_apps_are_looked_up" {
  command = plan

  assert {
    condition = (
      keys(azuread_application.fixture) == ["fixture-app"] &&
      azuread_application.fixture["fixture-app"].display_name == "aiplat-test-fixture" &&
      keys(data.azuread_service_principal.existing) == ["team-app"]
    )
    error_message = "create_registration apps are created; client_id apps are looked up."
  }
}

run "roles_follow_the_manifest" {
  command = plan

  assert {
    condition = (
      toset(keys(azuread_app_role_assignment.grant)) == toset(["fixture-app/LLM.Invoke.All", "fixture-app/MCP.Invoke.All", "team-app/LLM.Invoke.All"]) &&
      azuread_app_role_assignment.grant["fixture-app/MCP.Invoke.All"].app_role_id == "00000000-0000-0000-0000-0000000000d2"
    )
    error_message = "llm grants LLM.Invoke.All; any MCP server grants MCP.Invoke.All; nothing else."
  }
}

run "a_manifest_with_both_client_id_and_create_registration_is_rejected" {
  command = plan

  variables {
    manifest_dir = "tests/manifests/bad"
  }

  expect_failures = [check.manifests_are_valid]
}
