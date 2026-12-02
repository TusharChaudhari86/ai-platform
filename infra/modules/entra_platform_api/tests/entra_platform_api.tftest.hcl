# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {}

variables {
  platform_api_name             = "aiplat-platform-api-dev"
  identifier_uri                = "api://aiplat-platform-api-dev"
  vdi_client_name               = "aiplat-vdi-client-dev"
  owner_object_ids              = ["00000000-0000-0000-0000-0000000000a1"]
  assigned_principal_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  assigned_group_ids = {
    LLM = "00000000-0000-0000-0000-00000000011a"
    SSO = "00000000-0000-0000-0000-00000000033c"
  }
  llm_models  = ["gpt-5-mini"]
  mcp_servers = ["echo", "github"]
}

run "platform_api_is_single_tenant_with_its_uri" {
  command = plan

  assert {
    condition = (
      azuread_application.platform_api.display_name == "aiplat-platform-api-dev" &&
      azuread_application.platform_api.identifier_uris == toset(["api://aiplat-platform-api-dev"]) &&
      azuread_application.platform_api.sign_in_audience == "AzureADMyOrg"
    )
    error_message = "Single-tenant platform API with the given name and URI."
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
      toset([for r in azuread_application.platform_api.app_role : r.value if r.enabled]) == toset(["LLM.Invoke.gpt-5-mini", "MCP.Invoke.echo", "MCP.Invoke.github"]) &&
      alltrue([for r in azuread_application.platform_api.app_role : r.allowed_member_types == toset(["Application"])])
    )
    error_message = "One app role per model and per MCP server, for applications only (roles claim, D25)."
  }

  assert {
    condition     = toset([for r in azuread_application.platform_api.app_role : r.value if !r.enabled]) == toset(["LLM.Invoke.All", "MCP.Invoke.All"])
    error_message = "The catch-all roles of plan 5.2 stay, disabled, until a later release removes them (Entra deletes only disabled roles)."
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
    condition = (
      output.scope_ids["llm.invoke"] == uuidv5("url", "api://aiplat-platform-api-dev/scope/llm.invoke") &&
      output.app_role_ids["MCP.Invoke.echo"] == uuidv5("url", "api://aiplat-platform-api-dev/role/MCP.Invoke.echo") &&
      output.app_role_ids["LLM.Invoke.All"] == uuidv5("url", "api://aiplat-platform-api-dev/role/LLM.Invoke.All")
    )
    error_message = "Scope IDs derive from the names, so re-creating the app keeps them."
  }
}

run "only_assigned_callers_get_tokens" {
  command = plan

  assert {
    condition = (
      azuread_service_principal.platform_api.app_role_assignment_required &&
      keys(azuread_app_role_assignment.user) == ["00000000-0000-0000-0000-0000000000a1"]
    )
    error_message = "Assignment is required; the listed principals are assigned."
  }
}

run "access_groups_are_assigned_by_key" {
  command = plan

  assert {
    condition = (
      keys(azuread_app_role_assignment.group) == ["LLM", "SSO"] &&
      azuread_app_role_assignment.group["LLM"].principal_object_id == "00000000-0000-0000-0000-00000000011a" &&
      azuread_app_role_assignment.group["LLM"].app_role_id == "00000000-0000-0000-0000-000000000000"
    )
    error_message = "Members of any access group may get a platform token (default access); keys are static so new groups plan cleanly."
  }
}

run "tokens_carry_the_assigned_groups_by_default" {
  command = plan

  assert {
    condition     = azuread_application.platform_api.group_membership_claims == toset(["ApplicationGroup"])
    error_message = "Only groups assigned to the platform API go in the groups claim: no overage from unrelated groups."
  }
}

run "group_claims_can_be_widened" {
  command = plan

  variables {
    group_membership_claims = ["SecurityGroup"]
  }

  assert {
    condition     = azuread_application.platform_api.group_membership_claims == toset(["SecurityGroup"])
    error_message = "group_membership_claims is passed through."
  }
}

run "rejects_an_unknown_group_claim" {
  command = plan

  variables {
    group_membership_claims = ["Everything"]
  }

  expect_failures = [var.group_membership_claims]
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

run "azure_cli_can_be_preauthorized" {
  command = plan

  variables {
    preauthorize_azure_cli = true
  }

  assert {
    condition     = azuread_application_pre_authorized.azure_cli[0].authorized_client_id == "04b07795-8ddb-461a-bbee-02f9e1bf7b46"
    error_message = "The Azure CLI may request platform tokens when asked."
  }
}

run "rejects_no_owner" {
  command = plan

  variables {
    owner_object_ids = []
  }

  expect_failures = [var.owner_object_ids]
}
