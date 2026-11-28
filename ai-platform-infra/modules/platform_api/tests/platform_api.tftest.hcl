mock_provider "azuread" {
  mock_resource "azuread_application_registration" {
    defaults = {
      id        = "/applications/00000000-0000-0000-0000-000000000a01"
      client_id = "00000000-0000-0000-0000-000000000a02"
    }
  }
}

variables {
  environment            = "dev"
  tenant_id              = "00000000-0000-0000-0000-00000000000a"
  identifier_uri         = "api://00000000-0000-0000-0000-00000000000a/ai-platform-dev"
  owner_object_ids       = { onboarding = "00000000-0000-0000-0000-000000000b01" }
  obo_trusted_identities = { eastus = "00000000-0000-0000-0000-000000000c01" }
}

run "tokens_are_v2_assignment_required_without_groups" {
  command = apply

  assert {
    condition = (
      azuread_application_registration.api.requested_access_token_version == 2 &&
      azuread_application_registration.api.group_membership_claims == toset(["None"]) &&
      azuread_service_principal.api.app_role_assignment_required
    )
    error_message = "Platform API must issue v2 tokens, no groups claim, and require assignment."
  }
}

run "ids_are_stable_across_applies" {
  command = plan

  assert {
    condition = (
      output.scope_ids["mcp.invoke"] == uuidv5("url", "https://aiplat.internal/dev/scope/mcp.invoke") &&
      output.role_ids["Llm.Invoke.High"] == uuidv5("url", "https://aiplat.internal/dev/role/Llm.Invoke.High") &&
      output.scope_ids["mcp.invoke"] != uuidv5("url", "https://aiplat.internal/uat/scope/mcp.invoke")
    )
    error_message = "Scope and role IDs must be deterministic per environment."
  }

  assert {
    condition     = azuread_application_app_role.api["Platform.User"].allowed_member_types == toset(["User"]) && azuread_application_app_role.api["Mcp.Invoke"].allowed_member_types == toset(["Application"])
    error_message = "Platform.User is for users; invoke roles are for applications."
  }
}

run "obo_trust_uses_managed_identity_not_secret" {
  command = plan

  assert {
    condition = (
      azuread_application_federated_identity_credential.gateway["eastus"].subject == "00000000-0000-0000-0000-000000000c01" &&
      azuread_application_federated_identity_credential.gateway["eastus"].issuer == "https://login.microsoftonline.com/00000000-0000-0000-0000-00000000000a/v2.0"
    )
    error_message = "On-behalf-of trust must federate with the gateway managed identity."
  }
}

run "platform_clients_preauthorised_for_mcp_only" {
  command = apply

  assert {
    condition = alltrue([
      for pre in azuread_application_pre_authorized.clients : pre.permission_ids == toset([uuidv5("url", "https://aiplat.internal/dev/scope/mcp.invoke")])
    ]) && length(azuread_application_pre_authorized.clients) == 2
    error_message = "VDI and connector clients are pre-authorised for mcp.invoke only."
  }

  assert {
    condition     = one(azuread_application_redirect_uris.vdi).type == "PublicClient" && one(azuread_application_redirect_uris.connector).type == "Web"
    error_message = "VDI client uses the broker public redirect; connector uses web redirects."
  }
}

run "rejects_plain_identifier" {
  command = plan

  variables {
    identifier_uri = "ai-platform-dev"
  }

  expect_failures = [var.identifier_uri]
}

run "users_cannot_consent_to_any_scope" {
  command = plan

  assert {
    condition     = alltrue([for scope in azuread_application_permission_scope.api : scope.type == "Admin"])
    error_message = "Every platform scope must require admin consent so users cannot self-grant a tier."
  }
}
