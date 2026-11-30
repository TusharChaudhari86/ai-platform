# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks-system"
    }
  }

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

run "vault_lives_in_the_env_group" {
  command = plan

  assert {
    condition = (
      azurerm_key_vault.this.name == "kv-aiplat-dev-eus-acme" &&
      azurerm_key_vault.this.resource_group_name == "rg-aiplat-dev-eus" &&
      azurerm_key_vault.this.sku_name == "standard" &&
      azurerm_key_vault.this.tags["env"] == "dev"
    )
    error_message = "One Standard vault per environment, in its own group (plan D16)."
  }
}

run "azure_roles_only_and_not_used_by_vms" {
  command = plan

  assert {
    condition = (
      azurerm_key_vault.this.rbac_authorization_enabled &&
      !azurerm_key_vault.this.enabled_for_deployment &&
      !azurerm_key_vault.this.enabled_for_disk_encryption &&
      !azurerm_key_vault.this.enabled_for_template_deployment
    )
    error_message = "Access is by Azure role only."
  }
}

run "secure_defaults" {
  command = plan

  assert {
    condition = (
      azurerm_key_vault.this.purge_protection_enabled &&
      azurerm_key_vault.this.soft_delete_retention_days == 90 &&
      !azurerm_key_vault.this.public_network_access_enabled &&
      azurerm_key_vault.this.network_acls[0].default_action == "Deny"
    )
    error_message = "Defaults: purge protection, 90-day recovery, no public access."
  }
}

run "dev_values_allow_the_laptop_and_easy_teardown" {
  command = plan

  variables {
    soft_delete_retention_days = 7
    purge_protection_enabled   = false
    key_vault_allowed_ips      = ["203.0.113.10"]
  }

  assert {
    condition = (
      !azurerm_key_vault.this.purge_protection_enabled &&
      azurerm_key_vault.this.soft_delete_retention_days == 7 &&
      azurerm_key_vault.this.public_network_access_enabled &&
      azurerm_key_vault.this.network_acls[0].default_action == "Deny" &&
      toset(azurerm_key_vault.this.network_acls[0].ip_rules) == toset(["203.0.113.10"])
    )
    error_message = "DEV: public only for the listed IP, 7-day recovery, purge allowed."
  }
}

run "applier_manages_secrets_only" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.secrets_officer.role_definition_name == "Key Vault Secrets Officer" &&
      azurerm_role_assignment.secrets_officer.principal_id == "00000000-0000-0000-0000-0000000000a1"
    )
    error_message = "The person applying manages secrets, not keys or the vault's access."
  }
}

run "rejects_retention_under_7_days" {
  command = plan

  variables {
    soft_delete_retention_days = 3
  }

  expect_failures = [var.soft_delete_retention_days]
}

run "rejects_a_bad_ip" {
  command = plan

  variables {
    key_vault_allowed_ips = ["my-laptop"]
  }

  expect_failures = [var.key_vault_allowed_ips]
}

run "listed_subnets_pass_the_firewall" {
  command = plan

  variables {
    key_vault_allowed_subnets = ["aks_system", "aks_user"]
  }

  assert {
    condition = (
      azurerm_key_vault.this.public_network_access_enabled &&
      azurerm_key_vault.this.network_acls[0].default_action == "Deny" &&
      toset(azurerm_key_vault.this.network_acls[0].virtual_network_subnet_ids) == toset(["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks-system"])
    )
    error_message = "Only the listed subnets (and IPs) pass the firewall."
  }
}

run "rejects_an_unknown_subnet_key" {
  command = plan

  variables {
    key_vault_allowed_subnets = ["everything"]
  }

  expect_failures = [var.key_vault_allowed_subnets]
}
