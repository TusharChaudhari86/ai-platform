mock_provider "azurerm" {
  mock_data "azurerm_role_definition" {
    defaults = {
      role_definition_id = "11111111-1111-1111-1111-111111111111"
    }
  }

  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      principal_id = "22222222-2222-2222-2222-222222222222"
    }
  }

  mock_resource "azurerm_storage_account" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-aiplat-nonprod-ops-eus/providers/Microsoft.Storage/storageAccounts/staiplatnonprodtfacme"
    }
  }
}

mock_provider "azuread" {}

variables {
  zone                            = "nonprod"
  environments                    = ["dev", "uat"]
  tenant_id                       = "00000000-0000-0000-0000-00000000000a"
  subscription_id                 = "00000000-0000-0000-0000-00000000000b"
  state_account_suffix            = "acme"
  bootstrap_admin_group_object_id = "00000000-0000-0000-0000-00000000000c"
  compliance_group_object_id      = "00000000-0000-0000-0000-00000000000d"
  primary_region                  = "eastus"
  regions = {
    eastus = {
      address_space                 = ["10.10.0.0/24"]
      agents_subnet_cidr            = "10.10.0.0/26"
      private_endpoints_subnet_cidr = "10.10.0.64/27"
      egress_next_hop_ip            = "10.0.0.4"
      zones                         = ["1", "2", "3"]
    }
  }
  agents = {
    admin_ssh_public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDg2XvvQUNNbIcWVI6bR6jr/ddNwRuN0xgqVERd9ACtJHkRx9wYzv7aDdvxR7lHzfEPg/mlctmdIwl5Hkv1BJOgc/Q4S7PWB3wBBe/SrhsdSQrzrBbhozqbVpE5CbUlKOFj9Bmv6mszE161N7tJ9NoMIUSecsu/UtMvXBntTusVHVm4++FRNDNMO8Ejp92vqCtwnmYOMUDHpk4f5PxOvEdwUgQNs2FGMFktKDMv/NUx44aiJFJlG2KjVb/07VfEBYkXmwuLOcGfuNiPniFA6Q8TWALAU4LrgZeXswQPbkBBv0ZyuJ94ZDV7GEUb/JZuXCJbih4PzD7rbuhlniDDuiSB test-only"
    terraform_version    = "1.17.2"
  }
  tags = {
    owner       = "ai-platform"
    env         = "nonprod"
    data-class  = "internal"
    cost-centre = "cc-1"
  }
}

run "state_account_is_private_and_entra_only" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.state.name == "staiplatnonprodtfacme" &&
      azurerm_storage_account.state.public_network_access == "Disabled" &&
      azurerm_storage_account.state.shared_access_key_enabled == false &&
      azurerm_storage_account.state.min_tls_version == "TLS1_2" &&
      azurerm_storage_account.state.account_replication_type == "GZRS" &&
      azurerm_storage_account.state.blob_properties[0].versioning_enabled
    )
    error_message = "State account must be private, Entra-only, geo-redundant and versioned."
  }

  assert {
    condition     = length(azurerm_management_lock.state) == 1
    error_message = "State account must carry a delete lock by default."
  }
}

run "one_container_per_root" {
  command = plan

  assert {
    condition = toset(keys(azurerm_storage_container.state)) == toset([
      "bootstrap", "nonprod-landing", "nonprod-cluster", "nonprod-edge",
      "dev-core", "dev-gateway", "dev-onboarding",
      "uat-core", "uat-gateway", "uat-onboarding",
    ])
    error_message = "Containers must match the roots in plan section 7."
  }
}

run "each_container_written_by_one_role_only" {
  command = plan

  assert {
    condition = toset(keys(azurerm_role_assignment.state_writer)) == toset([
      "nonprod-landing|apply-infra-eastus", "nonprod-cluster|apply-infra-eastus", "nonprod-edge|apply-edge-eastus",
      "dev-core|apply-infra-eastus", "dev-gateway|apply-gateway-eastus", "dev-onboarding|apply-onboarding-eastus",
      "uat-core|apply-infra-eastus", "uat-gateway|apply-gateway-eastus", "uat-onboarding|apply-onboarding-eastus",
    ])
    error_message = "Each root's state must be writable only by its apply identity; bootstrap by no pipeline identity."
  }

  assert {
    condition     = azurerm_role_assignment.bootstrap_admins.principal_type == "Group"
    error_message = "Only the bootstrap admin group may write bootstrap state."
  }
}

run "plan_identity_cannot_write" {
  command = plan

  assert {
    condition = alltrue([
      for key, assignment in merge(azurerm_role_assignment.state_writer, azurerm_role_assignment.resource_group, azurerm_role_assignment.delegated_rbac_admin) :
      !startswith(key, "plan-") && !strcontains(key, "|plan-")
    ])
    error_message = "The plan identity must hold no write role."
  }

  assert {
    condition     = azurerm_role_assignment.plan_reader["plan-eastus"].role_definition_name == "Reader"
    error_message = "The plan identity reads the subscription."
  }
}

run "apply_infra_delegation_is_conditional" {
  command = plan

  assert {
    condition = alltrue([
      for assignment in azurerm_role_assignment.delegated_rbac_admin :
      assignment.condition_version == "2.0" &&
      strcontains(assignment.condition, "'ServicePrincipal'") &&
      strcontains(assignment.condition, "11111111-1111-1111-1111-111111111111")
    ])
    error_message = "Role assignment rights must be limited to listed roles and service principals."
  }

  assert {
    condition     = length(azurerm_role_assignment.delegated_rbac_admin) == 4
    error_message = "Delegation applies to landing, cluster and both core resource groups only."
  }
}

run "resource_groups_for_later_roots" {
  command = plan

  assert {
    condition = toset([for rg in azurerm_resource_group.this : rg.name]) == toset([
      "rg-aiplat-nonprod-ops-eus", "rg-aiplat-nonprod-landing-eus", "rg-aiplat-nonprod-cluster-eus",
      "rg-aiplat-dev-core-eus", "rg-aiplat-uat-core-eus", "rg-aiplat-nonprod-edge",
    ])
    error_message = "Resource groups must follow the naming convention in locals.tf."
  }
}

run "graph_grants_listed_not_applied_by_default" {
  command = plan

  assert {
    condition     = length(azuread_app_role_assignment.pipeline) == 0 && length(output.graph_grants_required) == 3
    error_message = "Graph permissions are handed to the identity team unless explicitly enabled."
  }
}

run "prod_has_identities_and_agents_in_both_regions" {
  command = plan

  variables {
    zone         = "prod"
    environments = ["prod"]
    regions = {
      eastus = {
        address_space                 = ["10.20.0.0/24"]
        agents_subnet_cidr            = "10.20.0.0/26"
        private_endpoints_subnet_cidr = "10.20.0.64/27"
        egress_next_hop_ip            = "10.0.0.4"
        zones                         = ["1", "2", "3"]
      }
      westus = {
        address_space                 = ["10.30.0.0/24"]
        agents_subnet_cidr            = "10.30.0.0/26"
        private_endpoints_subnet_cidr = "10.30.0.64/27"
        egress_next_hop_ip            = "10.1.0.4"
      }
    }
    tags = {
      owner       = "ai-platform"
      env         = "prod"
      data-class  = "confidential"
      cost-centre = "cc-1"
    }
  }

  assert {
    condition     = length(azurerm_user_assigned_identity.pipeline) == 10 && length(module.ops_region) == 2
    error_message = "Production needs every pipeline identity and an agent region in East US and West US."
  }

  assert {
    condition     = toset(keys(azurerm_storage_container.state)) == toset(["bootstrap", "prod-landing", "prod-cluster", "prod-edge", "prod-core", "prod-gateway", "prod-onboarding"])
    error_message = "Production containers must match the production roots."
  }
}

run "rejects_prod_environment_in_nonprod_zone" {
  command = plan

  variables {
    environments = ["dev", "prod"]
  }

  expect_failures = [var.environments]
}

run "rejects_placeholder_ids" {
  command = plan

  variables {
    tenant_id = "<tenant-guid>"
  }

  expect_failures = [var.tenant_id]
}

run "rejects_missing_tags" {
  command = plan

  variables {
    tags = { owner = "ai-platform" }
  }

  expect_failures = [var.tags]
}

run "rejects_local_redundant_state" {
  command = plan

  variables {
    state = { replication_type = "LRS" }
  }

  expect_failures = [var.state]
}

run "rejects_overlong_state_account_name" {
  command = plan

  variables {
    name_prefix          = "aiplatform"
    state_account_suffix = "acme01"
  }

  expect_failures = [azurerm_storage_account.state]
}

run "compliance_holds_legal_hold_on_every_core_group_only" {
  command = plan

  assert {
    condition = (
      toset(keys(azurerm_role_assignment.legal_hold)) == toset(["core-dev-eastus", "core-uat-eastus"]) &&
      alltrue([for a in azurerm_role_assignment.legal_hold : a.principal_type == "Group"]) &&
      length(azurerm_role_definition.legal_hold.permissions[0].actions) == 3
    )
    error_message = "Compliance gets only the legal hold role, on core resource groups only."
  }
}

run "managed_identity_operator_delegable_only_in_cluster_group" {
  command = plan

  override_data {
    target = data.azurerm_role_definition.delegable["Managed Identity Operator"]
    values = { role_definition_id = "99999999-9999-9999-9999-999999999999" }
  }

  assert {
    condition     = strcontains(azurerm_role_assignment.delegated_rbac_admin["apply-infra-eastus|cluster-eastus"].condition, "99999999-9999-9999-9999-999999999999")
    error_message = "The cluster group delegation must allow Managed Identity Operator for the kubelet identity."
  }

  assert {
    condition = alltrue([
      for key, assignment in azurerm_role_assignment.delegated_rbac_admin :
      !strcontains(assignment.condition, "99999999-9999-9999-9999-999999999999") if !endswith(key, "|cluster-eastus")
    ])
    error_message = "Managed Identity Operator must not be delegable on landing or core groups, where it would allow attaching workload identities to other compute."
  }
}
