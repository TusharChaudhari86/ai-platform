# Mocked provider: no Entra sign-in, nothing created.
mock_provider "azuread" {}

variables {
  name_prefix      = "RES-AIPLAT-DEV"
  owner_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  groups = {
    LLM = { description = "Chat models.", llm_models = ["gpt-5-mini", "claude-sonnet"] }
    MCP = { mcp_servers = ["echo"] }
    SSO = { sso_apps = ["ai-platform-poc"] }
  }
}

run "one_security_group_per_key_named_from_the_prefix" {
  command = plan

  assert {
    condition = (
      { for k, g in azuread_group.this : k => g.display_name } == { LLM = "RES-AIPLAT-DEV-LLM", MCP = "RES-AIPLAT-DEV-MCP", SSO = "RES-AIPLAT-DEV-SSO" } &&
      alltrue([for g in azuread_group.this : g.security_enabled && !coalesce(g.mail_enabled, false) && g.prevent_duplicate_names]) &&
      alltrue([for g in azuread_group.this : g.owners == toset(["00000000-0000-0000-0000-0000000000a1"])])
    )
    error_message = "Each key becomes a security group <prefix>-<KEY>, owned by the operators; a second group with the same name is refused."
  }
}

run "description_says_what_the_group_grants" {
  command = plan

  assert {
    condition = (
      azuread_group.this["LLM"].description == "Chat models. Grants LLM models: gpt-5-mini, claude-sonnet." &&
      azuread_group.this["MCP"].description == "Grants MCP servers: echo." &&
      azuread_group.this["SSO"].description == "Grants SSO apps: ai-platform-poc."
    )
    error_message = "Requesters and approvers see the grants in the group description."
  }
}

run "grants_are_inverted_per_resource" {
  command = apply

  override_resource {
    target = azuread_group.this["LLM"]
    values = { object_id = "00000000-0000-0000-0000-00000000011a" }
  }

  assert {
    condition = (
      keys(output.llm_model_group_ids) == ["claude-sonnet", "gpt-5-mini"] &&
      output.llm_model_group_ids["gpt-5-mini"] == ["00000000-0000-0000-0000-00000000011a"] &&
      keys(output.mcp_server_group_ids) == ["echo"] &&
      keys(output.sso_app_group_ids) == ["ai-platform-poc"] &&
      length(output.group_ids) == 3
    )
    error_message = "Consumers get, per model, MCP server and SSO app, the IDs of the groups that grant it."
  }
}

run "rejects_a_lower_case_key" {
  command = plan

  variables {
    groups = { llm = { llm_models = ["gpt-5-mini"] } }
  }

  expect_failures = [var.groups]
}

run "rejects_a_group_that_grants_nothing" {
  command = plan

  variables {
    groups = { EMPTY = {} }
  }

  expect_failures = [var.groups]
}

run "rejects_a_bad_prefix" {
  command = plan

  variables {
    name_prefix = "res aiplat"
  }

  expect_failures = [var.name_prefix]
}

run "lookup_mode_reads_groups_by_name_and_creates_nothing" {
  command = apply

  variables {
    create           = false
    owner_object_ids = []
  }

  override_data {
    target = data.azuread_group.this["MCP"]
    values = { object_id = "00000000-0000-0000-0000-00000000022b" }
  }

  assert {
    condition = (
      length(azuread_group.this) == 0 &&
      data.azuread_group.this["MCP"].display_name == "RES-AIPLAT-DEV-MCP" &&
      output.mcp_server_group_ids == { echo = ["00000000-0000-0000-0000-00000000022b"] }
    )
    error_message = "Enforcing stacks look the groups up by name and get the same maps."
  }
}

run "rejects_creating_without_an_owner" {
  command = plan

  variables {
    owner_object_ids = []
  }

  expect_failures = [var.owner_object_ids]
}
