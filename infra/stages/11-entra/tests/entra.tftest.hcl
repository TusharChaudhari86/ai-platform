# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {
  mock_data "azuread_client_config" {
    defaults = { object_id = "00000000-0000-0000-0000-0000000000a1" }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
  tenant_id       = "00000000-0000-0000-0000-000000000002"
  environment     = "dev"
  location        = "eastus"
  unique_suffix   = "acme"
  tags            = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
}

run "platform_api_is_named_per_environment" {
  command = plan

  assert {
    condition = (
      azuread_application.platform_api.display_name == "aiplat-dev-platform-api" &&
      azuread_application.platform_api.identifier_uris == toset(["api://aiplat-dev-platform-api"]) &&
      azuread_application.platform_api.sign_in_audience == "AzureADMyOrg"
    )
    error_message = "Single-tenant platform API named for the environment."
  }
}

run "users_get_scopes_and_apps_get_roles" {
  command = plan

  assert {
    condition = (
      toset([for s in azuread_application.platform_api.api[0].oauth2_permission_scope : s.value]) == toset(["llm.invoke", "mcp.invoke"]) &&
      alltrue([for s in azuread_application.platform_api.api[0].oauth2_permission_scope : s.type == "User"])
    )
    error_message = "Delegated scopes llm.invoke and mcp.invoke (scp claim)."
  }

  assert {
    condition = (
      toset([for r in azuread_application.platform_api.app_role : r.value]) == toset(["LLM.Invoke.All", "MCP.Invoke.All"]) &&
      alltrue([for r in azuread_application.platform_api.app_role : r.allowed_member_types == toset(["Application"])])
    )
    error_message = "App roles LLM.Invoke.All and MCP.Invoke.All for applications only (roles claim)."
  }
}

run "scope_and_role_values_differ_beyond_case" {
  command = plan

  assert {
    condition = length(setintersection(
      toset([for s in azuread_application.platform_api.api[0].oauth2_permission_scope : lower(s.value)]),
      toset([for r in azuread_application.platform_api.app_role : lower(r.value)])
    )) == 0
    error_message = "Entra rejects a scope and an app role with the same value in any case."
  }
}

run "ids_are_stable" {
  command = plan

  assert {
    condition     = output.platform_api.scope_ids["llm.invoke"] == uuidv5("url", "api://aiplat-dev-platform-api/scope/llm.invoke")
    error_message = "Scope IDs derive from the names, so re-creating the app keeps them."
  }
}

run "only_assigned_callers_get_tokens" {
  command = plan

  assert {
    condition = (
      azuread_service_principal.platform_api.app_role_assignment_required &&
      azuread_app_role_assignment.applier.principal_object_id == "00000000-0000-0000-0000-0000000000a1"
    )
    error_message = "Assignment is required; the applier is assigned."
  }
}

run "vdi_client_is_public_and_consented" {
  command = plan

  assert {
    condition = (
      azuread_application.vdi_client.fallback_public_client_enabled &&
      toset(azuread_service_principal_delegated_permission_grant.vdi_client.claim_values) == toset(["llm.invoke", "mcp.invoke"])
    )
    error_message = "The VDI client has no secret and admin consent for both scopes."
  }
}

run "azure_cli_is_not_preauthorized_by_default" {
  command = plan

  assert {
    condition     = length(azuread_application_pre_authorized.azure_cli) == 0
    error_message = "Production does not pre-authorize the Azure CLI."
  }
}

run "dev_preauthorizes_the_azure_cli" {
  command = plan

  variables {
    preauthorize_azure_cli = true
  }

  assert {
    condition     = azuread_application_pre_authorized.azure_cli[0].authorized_client_id == "04b07795-8ddb-461a-bbee-02f9e1bf7b46"
    error_message = "DEV lets the Azure CLI request platform tokens."
  }
}
