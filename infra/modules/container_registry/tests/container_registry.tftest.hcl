# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  name                 = "crtest"
  resource_group_name  = "rg-test"
  location             = "eastus"
  pusher_principal_ids = ["00000000-0000-0000-0000-0000000000a1"]
}

run "entra_only" {
  command = plan

  assert {
    condition = (
      !azurerm_container_registry.this.admin_enabled &&
      !azurerm_container_registry.this.anonymous_pull_enabled &&
      azurerm_container_registry.this.role_assignment_mode == "LegacyRegistryPermissions"
    )
    error_message = "No admin user, no anonymous pull, Azure roles on the registry."
  }
}

run "premium_without_ips_is_private" {
  command = plan

  assert {
    condition = (
      azurerm_container_registry.this.sku == "Premium" &&
      !azurerm_container_registry.this.public_network_access_enabled &&
      azurerm_container_registry.this.retention_policy_in_days == 7 &&
      azurerm_container_registry.this.zone_redundancy_enabled
    )
    error_message = "Premium default: public access off, 7-day retention, zone redundant."
  }
}

run "listed_ips_are_the_only_public_access" {
  command = plan

  variables {
    allowed_ips = ["203.0.113.10"]
  }

  assert {
    condition = (
      azurerm_container_registry.this.public_network_access_enabled &&
      one(azurerm_container_registry.this.network_rule_set).default_action == "Deny" &&
      [for r in one(azurerm_container_registry.this.network_rule_set).ip_rule : r.ip_range] == ["203.0.113.10"]
    )
    error_message = "Public access is denied except from the listed IPs."
  }
}

run "standard_is_public_without_rules" {
  command = plan

  variables {
    sku = "Standard"
  }

  assert {
    condition = (
      azurerm_container_registry.this.public_network_access_enabled &&
      length(azurerm_container_registry.this.network_rule_set) == 0 &&
      !azurerm_container_registry.this.zone_redundancy_enabled
    )
    error_message = "Standard cannot restrict network access."
  }
}

run "listed_principals_can_push" {
  command = plan

  assert {
    condition = (
      keys(azurerm_role_assignment.pusher) == ["00000000-0000-0000-0000-0000000000a1"] &&
      azurerm_role_assignment.pusher["00000000-0000-0000-0000-0000000000a1"].role_definition_name == "AcrPush"
    )
    error_message = "Only listed principals get AcrPush."
  }
}

run "rejects_basic_tier" {
  command = plan

  variables {
    sku = "Basic"
  }

  expect_failures = [var.sku]
}

run "rejects_ip_rules_on_standard" {
  command = plan

  variables {
    sku         = "Standard"
    allowed_ips = ["203.0.113.10"]
  }

  expect_failures = [var.allowed_ips]
}

run "rejects_a_bad_ip" {
  command = plan

  variables {
    allowed_ips = ["my-laptop"]
  }

  expect_failures = [var.allowed_ips]
}
