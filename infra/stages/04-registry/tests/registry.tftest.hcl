# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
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

run "registry_is_shared_by_the_zone" {
  command = plan

  assert {
    condition = (
      azurerm_container_registry.this.name == "acraiplatnonprodacme" &&
      azurerm_container_registry.this.resource_group_name == "rg-aiplat-nonprod-shared-eus" &&
      azurerm_container_registry.this.tags["env"] == "nonprod"
    )
    error_message = "One registry per zone, in the shared group (plan D16)."
  }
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
    registry_allowed_ips = ["203.0.113.10"]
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
    registry_sku = "Standard"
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

run "applier_can_push" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.pusher.role_definition_name == "AcrPush" &&
      azurerm_role_assignment.pusher.principal_id == "00000000-0000-0000-0000-0000000000a1"
    )
    error_message = "The person applying can push images."
  }
}

run "rejects_basic_tier" {
  command = plan

  variables {
    registry_sku = "Basic"
  }

  expect_failures = [var.registry_sku]
}

run "rejects_a_bad_ip" {
  command = plan

  variables {
    registry_allowed_ips = ["my-laptop"]
  }

  expect_failures = [var.registry_allowed_ips]
}

run "rejects_ip_rules_on_standard" {
  command = plan

  variables {
    registry_sku         = "Standard"
    registry_allowed_ips = ["203.0.113.10"]
  }

  expect_failures = [var.registry_allowed_ips]
}
