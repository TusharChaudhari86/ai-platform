# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_storage_container.state
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-shared-nonprod-eus/providers/Microsoft.Storage/storageAccounts/staiplattfnonprodeus/blobServices/default/containers/tfstate"
  }
}

variables {
  subscription_id     = "00000000-0000-0000-0000-000000000001"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
  zone                = "nonprod"
  environments        = ["dev", "uat"]
  location            = "eastus"
  tags                = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  operator_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  operator_ips        = ["203.0.113.10"]
}

run "shared_group_and_state_account_are_named_for_the_zone" {
  command = plan

  assert {
    condition = (
      azurerm_resource_group.shared.name == "rg-aiplat-shared-nonprod-eus" &&
      azurerm_resource_group.shared.tags["env"] == "nonprod" &&
      azurerm_storage_account.state.name == "staiplattfnonprodeus" &&
      azurerm_storage_account.state.resource_group_name == "rg-aiplat-shared-nonprod-eus" &&
      azurerm_storage_container.state.name == "tfstate"
    )
    error_message = "One shared group and one state account per zone, in CAF form."
  }
}

run "state_account_is_entra_only_and_recoverable" {
  command = plan

  assert {
    condition = (
      !azurerm_storage_account.state.shared_access_key_enabled &&
      azurerm_storage_account.state.default_to_oauth_authentication &&
      !azurerm_storage_account.state.allow_nested_items_to_be_public &&
      azurerm_storage_account.state.min_tls_version == "TLS1_2" &&
      azurerm_storage_account.state.blob_properties[0].versioning_enabled &&
      azurerm_storage_account.state.blob_properties[0].delete_retention_policy[0].days == 30
    )
    error_message = "Entra authentication only; overwritten or deleted state recoverable for 30 days."
  }
}

run "state_account_admits_only_operator_ips" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.state.network_rules[0].default_action == "Deny" &&
      toset(azurerm_storage_account.state.network_rules[0].ip_rules) == toset(["203.0.113.10"])
    )
    error_message = "Public access is denied except from the operators' IPs."
  }
}

run "operators_can_write_state_and_nothing_wider" {
  command = plan

  assert {
    condition = (
      keys(azurerm_role_assignment.state_writer) == ["00000000-0000-0000-0000-0000000000a1"] &&
      azurerm_role_assignment.state_writer["00000000-0000-0000-0000-0000000000a1"].role_definition_name == "Storage Blob Data Contributor" &&
      endswith(azurerm_role_assignment.state_writer["00000000-0000-0000-0000-0000000000a1"].scope, "/containers/tfstate")
    )
    error_message = "Listed operators get blob data access on the state container only."
  }
}

run "prod_zone_gets_its_own_names" {
  command = plan

  variables {
    zone         = "prod"
    environments = ["prod"]
  }

  assert {
    condition     = azurerm_resource_group.shared.name == "rg-aiplat-shared-prod-eus" && azurerm_storage_account.state.name == "staiplattfprodeus"
    error_message = "Production never shares state or groups with nonprod (plan D5)."
  }
}

run "rejects_missing_cost_centre" {
  command = plan

  variables {
    tags = { owner = "ai-platform", data-class = "internal" }
  }

  expect_failures = [var.tags]
}

run "rejects_a_slash_32_ip" {
  command = plan

  variables {
    operator_ips = ["203.0.113.10/32"]
  }

  expect_failures = [var.operator_ips]
}

run "rejects_no_operator" {
  command = plan

  variables {
    operator_object_ids = []
  }

  expect_failures = [var.operator_object_ids]
}
