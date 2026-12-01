# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {}

variables {
  name                          = "aiplat-mcp-gateway-dev"
  identifier_uri                = "api://aiplat-mcp-gateway-dev"
  owner_object_ids              = ["00000000-0000-0000-0000-0000000000a1"]
  assigned_principal_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  forwarder = {
    client_id                   = "00000000-0000-0000-0000-0000000000c1"
    service_principal_object_id = "00000000-0000-0000-0000-0000000000d1"
  }
}

run "gateway_api_is_single_tenant_with_v2_tokens" {
  command = plan

  assert {
    condition = (
      azuread_application.this.display_name == "aiplat-mcp-gateway-dev" &&
      azuread_application.this.identifier_uris == toset(["api://aiplat-mcp-gateway-dev"]) &&
      azuread_application.this.sign_in_audience == "AzureADMyOrg" &&
      azuread_application.this.api[0].requested_access_token_version == 2
    )
    error_message = "Single-tenant gateway API with v2 tokens (audience = client ID, issuer ends in /v2.0)."
  }
}

run "one_admin_scope_an_app_role_and_a_user_role" {
  command = plan

  assert {
    condition = (
      [for s in azuread_application.this.api[0].oauth2_permission_scope : s.value] == ["mcp.forward"] &&
      [for s in azuread_application.this.api[0].oauth2_permission_scope : s.type] == ["Admin"] &&
      { for r in azuread_application.this.app_role : r.value => r.allowed_member_types } == { "MCP.Forward.All" = toset(["Application"]), "MCP.Use" = toset(["User"]) }
    )
    error_message = "Users' server tokens carry scp mcp.forward (admin consent only) and, when assigned, roles MCP.Use; APIM's app-path tokens carry roles MCP.Forward.All."
  }
}

run "ids_are_stable" {
  command = plan

  assert {
    condition = (
      output.scope_ids["mcp.forward"] == uuidv5("url", "api://aiplat-mcp-gateway-dev/scope/mcp.forward") &&
      output.app_role_ids["MCP.Forward.All"] == uuidv5("url", "api://aiplat-mcp-gateway-dev/role/MCP.Forward.All") &&
      output.app_role_ids["MCP.Use"] == uuidv5("url", "api://aiplat-mcp-gateway-dev/role/MCP.Use")
    )
    error_message = "Scope and role IDs derive from the names, so re-creating the app keeps them."
  }
}

run "only_assigned_users_and_the_forwarder_get_server_tokens" {
  command = plan

  assert {
    condition = (
      azuread_service_principal.this.app_role_assignment_required &&
      keys(azuread_app_role_assignment.user) == ["00000000-0000-0000-0000-0000000000a1"] &&
      azuread_app_role_assignment.user["00000000-0000-0000-0000-0000000000a1"].app_role_id == uuidv5("url", "api://aiplat-mcp-gateway-dev/role/MCP.Use") &&
      azuread_app_role_assignment.forwarder.principal_object_id == "00000000-0000-0000-0000-0000000000d1" &&
      azuread_app_role_assignment.forwarder.app_role_id == uuidv5("url", "api://aiplat-mcp-gateway-dev/role/MCP.Forward.All")
    )
    error_message = "Listed users hold MCP.Use, which APIM and mcp-gateway require in users' server tokens (diagram step 5); the forwarder holds MCP.Forward.All for app callers; app-only tokens need assignment."
  }
}

run "only_the_forwarder_may_exchange_without_consent" {
  command = plan

  assert {
    condition = (
      azuread_application_pre_authorized.forwarder.authorized_client_id == "00000000-0000-0000-0000-0000000000c1" &&
      azuread_application_pre_authorized.forwarder.permission_ids == toset([uuidv5("url", "api://aiplat-mcp-gateway-dev/scope/mcp.forward")]) &&
      azuread_service_principal_delegated_permission_grant.forwarder.service_principal_object_id == "00000000-0000-0000-0000-0000000000d1" &&
      azuread_service_principal_delegated_permission_grant.forwarder.claim_values == toset(["mcp.forward"]) &&
      azuread_service_principal_delegated_permission_grant.forwarder.user_object_id == null
    )
    error_message = "The platform API is pre-authorized and admin-consented for mcp.forward, for every user."
  }
}

run "rejects_a_bad_identifier_uri" {
  command = plan

  variables {
    identifier_uri = "https://gateway.example"
  }

  expect_failures = [var.identifier_uri]
}

run "rejects_no_owner" {
  command = plan

  variables {
    owner_object_ids = []
  }

  expect_failures = [var.owner_object_ids]
}
