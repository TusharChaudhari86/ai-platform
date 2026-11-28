mock_provider "azurerm" {}

variables {
  name_prefix         = "aiplat"
  zone                = "nonprod"
  location            = "eastus"
  region_code         = "eus"
  resource_group_name = "rg-aiplat-nonprod-ops-eus"
  state_account_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/staiplatnonprodtf"
  network = {
    address_space                 = ["10.10.0.0/24"]
    agents_subnet_cidr            = "10.10.0.0/26"
    private_endpoints_subnet_cidr = "10.10.0.64/27"
    egress_next_hop_ip            = "10.0.0.4"
    operator_cidrs                = ["10.200.0.0/16"]
  }
  pools = {
    plan  = { instances = 1, identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ops/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-plan"] }
    apply = { instances = 1, identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ops/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-apply-infra", "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ops/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-apply-gateway"] }
  }
  agent = {
    admin_ssh_public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDg2XvvQUNNbIcWVI6bR6jr/ddNwRuN0xgqVERd9ACtJHkRx9wYzv7aDdvxR7lHzfEPg/mlctmdIwl5Hkv1BJOgc/Q4S7PWB3wBBe/SrhsdSQrzrBbhozqbVpE5CbUlKOFj9Bmv6mszE161N7tJ9NoMIUSecsu/UtMvXBntTusVHVm4++FRNDNMO8Ejp92vqCtwnmYOMUDHpk4f5PxOvEdwUgQNs2FGMFktKDMv/NUx44aiJFJlG2KjVb/07VfEBYkXmwuLOcGfuNiPniFA6Q8TWALAU4LrgZeXswQPbkBBv0ZyuJ94ZDV7GEUb/JZuXCJbih4PzD7rbuhlniDDuiSB test-only"
    terraform_version    = "1.17.2"
  }
  tags = { owner = "ai-platform" }
}

run "pools_carry_only_their_own_identities" {
  command = plan

  assert {
    condition     = azurerm_linux_virtual_machine_scale_set.pool["plan"].identity[0].identity_ids == toset([var.pools.plan.identity_ids[0]])
    error_message = "The plan pool must hold only the plan identity."
  }

  assert {
    condition     = length(azurerm_linux_virtual_machine_scale_set.pool["apply"].identity[0].identity_ids) == 2
    error_message = "The apply pool must hold exactly the apply identities it was given."
  }
}

run "agents_are_private_and_hardened" {
  command = plan

  assert {
    condition = alltrue([
      for pool in azurerm_linux_virtual_machine_scale_set.pool :
      length(pool.network_interface[0].ip_configuration[0].public_ip_address) == 0 &&
      pool.disable_password_authentication && pool.encryption_at_host_enabled &&
      pool.secure_boot_enabled && pool.vtpm_enabled && !pool.overprovision
    ])
    error_message = "Agents must have no public IP, no password login, encryption at host and trusted launch."
  }

  assert {
    condition     = azurerm_subnet.agents.default_outbound_access_enabled == false
    error_message = "Agent subnet must not have default outbound internet access."
  }

  assert {
    condition     = one([for rule in azurerm_network_security_group.agents.security_rule : rule.access if rule.direction == "Inbound"]) == "Deny"
    error_message = "Agent subnet must deny all inbound traffic."
  }

  assert {
    condition     = azurerm_route_table.agents.bgp_route_propagation_enabled == false && one(azurerm_route_table.agents.route).next_hop_in_ip_address == "10.0.0.4"
    error_message = "All agent egress must go to the firewall without learned routes."
  }
}

run "state_endpoint_reachable_only_from_agents_and_operators" {
  command = plan

  assert {
    condition = toset(one([
      for rule in azurerm_network_security_group.private_endpoints.security_rule : rule.source_address_prefixes if rule.access == "Allow"
    ])) == toset(["10.10.0.0/26", "10.200.0.0/16"])
    error_message = "Only the agent subnet and operator networks may reach the state endpoint."
  }
}

run "optional_hub_and_dns_are_skipped_when_unset" {
  command = plan

  assert {
    condition     = length(azurerm_virtual_network_peering.to_hub) == 0
    error_message = "No peering is created without a hub VNet ID."
  }

  assert {
    condition     = length(azurerm_private_endpoint.state.private_dns_zone_group) == 0
    error_message = "No DNS zone group is created without a central zone ID."
  }
}

run "hub_and_dns_are_used_when_set" {
  command = plan

  variables {
    blob_private_dns_zone_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/dns/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"
    network = {
      address_space                 = ["10.10.0.0/24"]
      agents_subnet_cidr            = "10.10.0.0/26"
      private_endpoints_subnet_cidr = "10.10.0.64/27"
      egress_next_hop_ip            = "10.0.0.4"
      hub_vnet_id                   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/hub/providers/Microsoft.Network/virtualNetworks/hub"
    }
  }

  assert {
    condition     = length(azurerm_virtual_network_peering.to_hub) == 1 && length(azurerm_private_endpoint.state.private_dns_zone_group) == 1
    error_message = "Peering and DNS zone group must be created when their IDs are given."
  }
}

run "rejects_unpinned_terraform_version" {
  command = plan

  variables {
    agent = {
      admin_ssh_public_key = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDg2XvvQUNNbIcWVI6bR6jr/ddNwRuN0xgqVERd9ACtJHkRx9wYzv7aDdvxR7lHzfEPg/mlctmdIwl5Hkv1BJOgc/Q4S7PWB3wBBe/SrhsdSQrzrBbhozqbVpE5CbUlKOFj9Bmv6mszE161N7tJ9NoMIUSecsu/UtMvXBntTusVHVm4++FRNDNMO8Ejp92vqCtwnmYOMUDHpk4f5PxOvEdwUgQNs2FGMFktKDMv/NUx44aiJFJlG2KjVb/07VfEBYkXmwuLOcGfuNiPniFA6Q8TWALAU4LrgZeXswQPbkBBv0ZyuJ94ZDV7GEUb/JZuXCJbih4PzD7rbuhlniDDuiSB test-only"
      terraform_version    = "latest"
    }
  }

  expect_failures = [var.agent]
}

run "rejects_bad_cidr" {
  command = plan

  variables {
    network = {
      address_space                 = ["10.10.0.0/33"]
      agents_subnet_cidr            = "10.10.0.0/26"
      private_endpoints_subnet_cidr = "10.10.0.64/27"
      egress_next_hop_ip            = "10.0.0.4"
    }
  }

  expect_failures = [var.network]
}
