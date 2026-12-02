# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {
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
  manifest_dir                = "tests/manifests/good"
  platform_api_identifier_uri = "api://aiplat-platform-api-dev"
  owner_object_ids            = ["00000000-0000-0000-0000-0000000000a1"]
  platform_resources          = { llm_models = ["gpt-5-mini"], mcp_servers = ["echo"] }
}

run "fixtures_are_registered_and_real_apps_are_looked_up" {
  command = plan

  assert {
    condition = (
      keys(azuread_application.fixture) == ["fixture-app"] &&
      azuread_application.fixture["fixture-app"].display_name == "aiplat-test-fixture" &&
      toset(keys(data.azuread_service_principal.existing)) == toset(["team-app", "worker-app"])
    )
    error_message = "create_registration apps are created; client_id apps are looked up."
  }
}

run "background_apps_get_one_role_per_model_and_server_listed" {
  command = plan

  assert {
    condition = (
      toset(keys(azuread_app_role_assignment.grant)) == toset(["team-app/LLM.Invoke.gpt-5-mini", "worker-app/MCP.Invoke.echo"]) &&
      azuread_app_role_assignment.grant["worker-app/MCP.Invoke.echo"].app_role_id == "00000000-0000-0000-0000-0000000000d2" &&
      tolist(output.apps["team-app"].roles) == tolist(["LLM.Invoke.gpt-5-mini"])
    )
    error_message = "Each model in llm_models and each server in mcp_servers is one app role; nothing else (D25)."
  }
}

run "sso_frontends_get_no_app_roles" {
  command = plan

  assert {
    condition = (
      length([for k in keys(azuread_app_role_assignment.grant) : k if startswith(k, "fixture-app/")]) == 0 &&
      length(output.apps["fixture-app"].roles) == 0
    )
    error_message = "An SSO frontend acts only for signed-in users: scopes yes, app roles never (D25)."
  }
}

run "the_old_llm_flag_is_rejected" {
  command = plan

  variables {
    manifest_dir = "tests/manifests/legacy"
  }

  expect_failures = [check.manifests_are_valid]
}

run "a_manifest_asking_for_something_not_offered_is_rejected" {
  command = plan

  variables {
    manifest_dir = "tests/manifests/unoffered"
  }

  expect_failures = [check.manifests_ask_for_offered_resources]
}

run "sso_frontends_get_redirect_scopes_and_consent" {
  command = plan

  assert {
    condition = (
      toset(one(azuread_application.fixture["fixture-app"].web).redirect_uris) == toset(["http://localhost:8400/"]) &&
      toset([for a in one(azuread_application.fixture["fixture-app"].required_resource_access).resource_access : a.id]) == toset(["00000000-0000-0000-0000-0000000000f1", "00000000-0000-0000-0000-0000000000f2"]) &&
      keys(azuread_service_principal_delegated_permission_grant.sso) == ["fixture-app"] &&
      toset(azuread_service_principal_delegated_permission_grant.sso["fixture-app"].claim_values) == toset(["llm.invoke", "mcp.invoke"]) &&
      length(output.apps["team-app"].sso_scopes) == 0
    )
    error_message = "sso_redirect_uris adds the redirect, the scopes mirroring the roles, and admin consent; other apps get none."
  }
}

run "an_sso_redirect_over_plain_http_is_rejected" {
  command = plan

  variables {
    manifest_dir = "tests/manifests/bad-sso"
  }

  expect_failures = [check.manifests_are_valid]
}

run "a_manifest_with_both_client_id_and_create_registration_is_rejected" {
  command = plan

  variables {
    manifest_dir = "tests/manifests/bad"
  }

  expect_failures = [check.manifests_are_valid]
}

run "only_access_group_members_sign_in_to_an_sso_frontend" {
  command = plan

  variables {
    sso_group_ids = { fixture-app = ["00000000-0000-0000-0000-00000000033c"] }
  }

  assert {
    condition = (
      azuread_service_principal.fixture["fixture-app"].app_role_assignment_required &&
      keys(azuread_app_role_assignment.sso_group) == ["fixture-app/00000000-0000-0000-0000-00000000033c"] &&
      azuread_app_role_assignment.sso_group["fixture-app/00000000-0000-0000-0000-00000000033c"].principal_object_id == "00000000-0000-0000-0000-00000000033c" &&
      azuread_app_role_assignment.sso_group["fixture-app/00000000-0000-0000-0000-00000000033c"].app_role_id == "00000000-0000-0000-0000-000000000000"
    )
    error_message = "An SSO frontend requires assignment; the access groups that grant it are assigned (default access), so only their members can sign in."
  }
}

run "an_sso_grant_for_an_app_that_is_not_an_sso_frontend_is_rejected" {
  command = plan

  variables {
    sso_group_ids = { team-app = ["00000000-0000-0000-0000-00000000033c"] }
  }

  expect_failures = [azuread_app_role_assignment.sso_group]
}
