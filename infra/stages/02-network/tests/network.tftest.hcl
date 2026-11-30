# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  subscription_id    = "00000000-0000-0000-0000-000000000001"
  tenant_id          = "00000000-0000-0000-0000-000000000002"
  environment        = "dev"
  location           = "eastus"
  unique_suffix      = "acme"
  tags               = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  vnet_address_space = "10.20.0.0/22"
}

run "vnet_lives_in_the_env_group" {
  command = plan

  assert {
    condition = (
      azurerm_virtual_network.this.name == "vnet-aiplat-dev-eus" &&
      azurerm_virtual_network.this.resource_group_name == "rg-aiplat-dev-eus" &&
      azurerm_virtual_network.this.tags["env"] == "dev"
    )
    error_message = "The VNet belongs to DEV's own group (plan D16)."
  }
}

run "range_splits_into_four_subnets" {
  command = plan

  assert {
    condition = (
      azurerm_subnet.this["aks_system"].address_prefixes[0] == "10.20.0.0/24" &&
      azurerm_subnet.this["aks_user"].address_prefixes[0] == "10.20.1.0/24" &&
      azurerm_subnet.this["private_endpoints"].address_prefixes[0] == "10.20.2.0/24" &&
      azurerm_subnet.this["apim"].address_prefixes[0] == "10.20.3.0/24" &&
      length(azurerm_subnet.this) == 4
    )
    error_message = "The range splits into four equal subnets."
  }
}

run "every_subnet_has_an_nsg_and_no_default_outbound" {
  command = plan

  assert {
    condition     = length(azurerm_subnet_network_security_group_association.this) == 4 && length(azurerm_network_security_group.this) == 4
    error_message = "Each subnet gets its own NSG."
  }

  assert {
    condition     = alltrue([for s in azurerm_subnet.this : s.default_outbound_access_enabled == false])
    error_message = "No subnet has implicit internet egress."
  }

  assert {
    condition = (
      azurerm_subnet.this["private_endpoints"].private_endpoint_network_policies == "Enabled" &&
      azurerm_subnet.this["aks_user"].private_endpoint_network_policies == "Disabled"
    )
    error_message = "NSG rules apply to private endpoints in their subnet."
  }
}

run "subnets_get_service_endpoints_for_what_they_call" {
  command = plan

  assert {
    condition = (
      toset([for e in azurerm_subnet.this["aks_system"].service_endpoint : e.service]) == toset(["Microsoft.KeyVault", "Microsoft.EventHub", "Microsoft.Storage"]) &&
      toset([for e in azurerm_subnet.this["aks_user"].service_endpoint : e.service]) == toset(["Microsoft.KeyVault", "Microsoft.EventHub", "Microsoft.Storage"]) &&
      toset([for e in azurerm_subnet.this["apim"].service_endpoint : e.service]) == toset(["Microsoft.EventHub", "Microsoft.CognitiveServices"]) &&
      length(azurerm_subnet.this["private_endpoints"].service_endpoint) == 0
    )
    error_message = "AKS subnets reach Key Vault, Event Hubs and Storage; APIM reaches Event Hubs and Azure OpenAI."
  }
}

run "apim_subnet_admits_only_what_apim_needs" {
  command = plan

  assert {
    condition = (
      azurerm_network_security_rule.apim_inbound["management"].destination_port_range == "3443" &&
      azurerm_network_security_rule.apim_inbound["management"].source_address_prefix == "ApiManagement" &&
      azurerm_network_security_rule.apim_inbound["load-balancer"].destination_port_range == "6390" &&
      azurerm_network_security_rule.apim_inbound["client-https"].destination_port_range == "443" &&
      length(azurerm_network_security_rule.apim_inbound) == 3
    )
    error_message = "APIM subnet admits client HTTPS, APIM management and the load balancer probe only."
  }

  assert {
    condition     = alltrue([for r in azurerm_network_security_rule.apim_inbound : r.network_security_group_name == "nsg-aiplat-dev-eus-apim"])
    error_message = "Rules belong to the APIM subnet's NSG only."
  }
}

run "without_a_firewall_aks_uses_its_load_balancer" {
  command = plan

  assert {
    condition     = length(azurerm_route_table.egress) == 0 && length(azurerm_subnet_route_table_association.egress) == 0
    error_message = "No route table when there is no firewall."
  }

  assert {
    condition     = output.aks_outbound_type == "loadBalancer"
    error_message = "Stage 9 uses loadBalancer egress."
  }
}

run "with_a_firewall_aks_subnets_route_to_it" {
  command = plan

  variables {
    firewall_private_ip = "10.0.0.4"
  }

  assert {
    condition = (
      azurerm_route_table.egress[0].name == "rt-aiplat-dev-eus" &&
      azurerm_route_table.egress[0].bgp_route_propagation_enabled == false &&
      one(azurerm_route_table.egress[0].route).next_hop_in_ip_address == "10.0.0.4"
    )
    error_message = "Default route goes to the firewall."
  }

  assert {
    condition     = toset(keys(azurerm_subnet_route_table_association.egress)) == toset(["aks_system", "aks_user"])
    error_message = "Only AKS subnets use the firewall route; private endpoints do not."
  }

  assert {
    condition     = output.aks_outbound_type == "userDefinedRouting"
    error_message = "Stage 9 uses userDefinedRouting egress."
  }
}

run "rejects_a_public_range" {
  command = plan

  variables {
    vnet_address_space = "20.0.0.0/22"
  }

  expect_failures = [var.vnet_address_space]
}

run "rejects_a_range_smaller_than_slash_22" {
  command = plan

  variables {
    vnet_address_space = "10.20.0.0/24"
  }

  expect_failures = [var.vnet_address_space]
}

run "rejects_a_bad_firewall_ip" {
  command = plan

  variables {
    firewall_private_ip = "fw.example"
  }

  expect_failures = [var.firewall_private_ip]
}
