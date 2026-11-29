# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = { object_id = "00000000-0000-0000-0000-0000000000a1" }
  }
}

variables {
  subscription_id   = "00000000-0000-0000-0000-000000000001"
  tenant_id         = "00000000-0000-0000-0000-000000000002"
  environment       = "dev"
  location          = "eastus"
  unique_suffix     = "acme"
  tags              = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  state_allowed_ips = ["203.0.113.10"]
}

run "creates_the_env_and_shared_groups" {
  command = plan

  assert {
    condition     = azurerm_resource_group.env.name == "rg-aiplat-dev-eus" && azurerm_resource_group.shared.name == "rg-aiplat-nonprod-shared-eus"
    error_message = "One DEV group and one nonprod shared group (plan D16)."
  }

  assert {
    condition     = azurerm_resource_group.env.tags["env"] == "dev" && azurerm_resource_group.shared.tags["env"] == "nonprod"
    error_message = "The env tag is the environment for its own group and the zone for the shared group."
  }
}

run "state_account_is_entra_only_and_recoverable" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.state.name == "staiplatnonprodtfacme" &&
      azurerm_storage_account.state.resource_group_name == "rg-aiplat-nonprod-shared-eus" &&
      !azurerm_storage_account.state.shared_access_key_enabled &&
      azurerm_storage_account.state.default_to_oauth_authentication &&
      !azurerm_storage_account.state.allow_nested_items_to_be_public &&
      azurerm_storage_account.state.min_tls_version == "TLS1_2"
    )
    error_message = "State account lives in the shared group and accepts Entra authentication only."
  }

  assert {
    condition = (
      azurerm_storage_account.state.blob_properties[0].versioning_enabled &&
      azurerm_storage_account.state.blob_properties[0].delete_retention_policy[0].days == 30
    )
    error_message = "Overwritten or deleted state must be recoverable for 30 days."
  }
}

run "state_account_admits_only_listed_ips" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.state.network_rules[0].default_action == "Deny" &&
      toset(azurerm_storage_account.state.network_rules[0].ip_rules) == toset(["203.0.113.10"])
    )
    error_message = "Public access is denied except from the listed IPs."
  }
}

run "applier_can_write_state_and_nothing_wider" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.state_writer.role_definition_name == "Storage Blob Data Contributor" &&
      azurerm_role_assignment.state_writer.principal_id == "00000000-0000-0000-0000-0000000000a1"
    )
    error_message = "Only the person applying gets blob data access, and only on the state container."
  }
}

run "rejects_missing_cost_centre" {
  command = plan

  variables {
    tags = { owner = "ai-platform", data-class = "internal" }
  }

  expect_failures = [var.tags]
}

run "rejects_a_slash_32_ip_rule" {
  command = plan

  variables {
    state_allowed_ips = ["203.0.113.10/32"]
  }

  expect_failures = [var.state_allowed_ips]
}

run "rejects_no_allowed_ip" {
  command = plan

  variables {
    state_allowed_ips = []
  }

  expect_failures = [var.state_allowed_ips]
}
