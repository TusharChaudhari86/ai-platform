# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  name                = "kv-test"
  resource_group_name = "rg-test"
  location            = "eastus"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
}

run "azure_roles_only_and_not_used_by_vms" {
  command = plan

  assert {
    condition = (
      azurerm_key_vault.this.sku_name == "standard" &&
      azurerm_key_vault.this.rbac_authorization_enabled &&
      !azurerm_key_vault.this.enabled_for_deployment &&
      !azurerm_key_vault.this.enabled_for_disk_encryption &&
      !azurerm_key_vault.this.enabled_for_template_deployment
    )
    error_message = "Standard vault, access by Azure role only."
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

run "listed_ips_and_subnets_pass_the_firewall" {
  command = plan

  variables {
    soft_delete_retention_days = 7
    purge_protection_enabled   = false
    allowed_ips                = ["203.0.113.10"]
    allowed_subnet_ids         = ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-aks"]
  }

  assert {
    condition = (
      !azurerm_key_vault.this.purge_protection_enabled &&
      azurerm_key_vault.this.soft_delete_retention_days == 7 &&
      azurerm_key_vault.this.public_network_access_enabled &&
      azurerm_key_vault.this.network_acls[0].default_action == "Deny" &&
      toset(azurerm_key_vault.this.network_acls[0].ip_rules) == toset(["203.0.113.10"]) &&
      length(azurerm_key_vault.this.network_acls[0].virtual_network_subnet_ids) == 1
    )
    error_message = "Only the listed IPs and subnets pass the firewall."
  }
}

run "listed_principals_manage_secrets_only" {
  command = plan

  variables {
    secrets_officer_principal_ids = ["00000000-0000-0000-0000-0000000000a1"]
  }

  assert {
    condition     = azurerm_role_assignment.secrets_officer["00000000-0000-0000-0000-0000000000a1"].role_definition_name == "Key Vault Secrets Officer"
    error_message = "Listed principals manage secrets, not keys or the vault's access."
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
    allowed_ips = ["my-laptop"]
  }

  expect_failures = [var.allowed_ips]
}
