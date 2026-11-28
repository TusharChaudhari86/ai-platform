mock_provider "azuread" {
  mock_data "azuread_application" {
    defaults = {
      id        = "/applications/00000000-0000-0000-0000-000000000a01"
      client_id = "00000000-0000-0000-0000-000000000a02"
      oauth2_permission_scope_ids = {
        "mcp.invoke"          = "00000000-0000-0000-0000-0000000000f1"
        "llm.invoke.standard" = "00000000-0000-0000-0000-0000000000f2"
        "llm.invoke.high"     = "00000000-0000-0000-0000-0000000000f3"
      }
      app_role_ids = {
        "Mcp.Invoke"          = "00000000-0000-0000-0000-0000000000f4"
        "Llm.Invoke.Standard" = "00000000-0000-0000-0000-0000000000f5"
        "Llm.Invoke.High"     = "00000000-0000-0000-0000-0000000000f6"
      }
    }
  }
  mock_data "azuread_service_principal" {
    defaults = {
      object_id                   = "00000000-0000-0000-0000-000000000e01"
      oauth2_permission_scope_ids = { "read.content" = "00000000-0000-0000-0000-000000000e02" }
    }
  }
}

variables {
  environment    = "dev"
  identifier_uri = "api://00000000-0000-0000-0000-00000000000a/ai-platform-dev"
  manifests_root = "../../scripts/onboarding/examples"
}

run "grants_come_from_the_platform_api_found_by_uri" {
  command = plan

  assert {
    condition = (
      data.azuread_application.platform.identifier_uri == "api://00000000-0000-0000-0000-00000000000a/ai-platform-dev" &&
      output.summary.apps_onboarded == tolist(["example-agent", "example-chat"])
    )
    error_message = "Onboarding must find the platform API by identifier URI and grant every enabled example app."
  }
}
