mock_provider "azuread" {
  mock_data "azuread_service_principal" {
    defaults = {
      object_id                   = "00000000-0000-0000-0000-000000000e01"
      oauth2_permission_scope_ids = { "read.content" = "00000000-0000-0000-0000-000000000e02" }
    }
  }
}

variables {
  environment    = "dev"
  manifests_root = "../../scripts/onboarding/examples"
  platform_api = {
    application_id              = "/applications/00000000-0000-0000-0000-000000000a01"
    service_principal_object_id = "00000000-0000-0000-0000-000000000a03"
    scope_ids = {
      "mcp.invoke"          = "00000000-0000-0000-0000-0000000000f1"
      "llm.invoke.standard" = "00000000-0000-0000-0000-0000000000f2"
      "llm.invoke.high"     = "00000000-0000-0000-0000-0000000000f3"
    }
    role_ids = {
      "Mcp.Invoke"          = "00000000-0000-0000-0000-0000000000f4"
      "Llm.Invoke.Standard" = "00000000-0000-0000-0000-0000000000f5"
      "Llm.Invoke.High"     = "00000000-0000-0000-0000-0000000000f6"
    }
  }
}

run "app_only_gets_roles_delegated_gets_scopes" {
  command = plan

  assert {
    condition     = toset(keys(azuread_app_role_assignment.app)) == toset(["example-agent|Mcp.Invoke", "example-agent|Llm.Invoke.High"])
    error_message = "The app-only example gets exactly Mcp.Invoke and the high LLM role."
  }

  assert {
    condition = (
      keys(azuread_application_pre_authorized.app) == ["example-chat"] &&
      azuread_application_pre_authorized.app["example-chat"].permission_ids == toset(["00000000-0000-0000-0000-0000000000f1", "00000000-0000-0000-0000-0000000000f2"])
    )
    error_message = "The delegated example is pre-authorised for mcp.invoke and the standard LLM scope only."
  }
}

run "servers_create_entitlement_roles_and_api_access" {
  command = plan

  assert {
    condition = (
      keys(azuread_application_app_role.server) == ["servicenow"] &&
      azuread_application_app_role.server["servicenow"].role_id == uuidv5("url", "https://aiplat.internal/dev/server/servicenow") &&
      azuread_application_app_role.server["servicenow"].allowed_member_types == toset(["User"])
    )
    error_message = "Vendor-token servers get a stable user role; on-behalf-of servers do not."
  }

  assert {
    condition     = keys(azuread_application_api_access.downstream) == ["00000000-0000-0000-0000-0000000000d1"]
    error_message = "On-behalf-of servers add one API permission entry per downstream API."
  }
}

run "excluded_app_is_skipped" {
  command = plan

  variables {
    excluded_app_keys = ["example-agent"]
  }

  assert {
    condition     = length(azuread_app_role_assignment.app) == 0
    error_message = "An excluded app gets no grants."
  }

  assert {
    condition     = output.summary.apps_excluded == tolist(["example-agent"])
    error_message = "An excluded app is reported."
  }
}

run "rejects_app_only_app_on_obo_server" {
  command = plan

  variables {
    manifests_root = "./tests/fixtures/bad"
  }

  expect_failures = [output.summary]
}
