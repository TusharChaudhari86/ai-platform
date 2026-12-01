# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  name                = "vnet-test"
  resource_group_name = "rg-test"
  location            = "eastus"
  tags                = { env = "dev" }
  address_space       = "10.20.0.0/22"
  subnets = {
    aks = {
      name              = "snet-aks"
      address_prefix    = "10.20.0.0/24"
      nsg_name          = "nsg-aks"
      service_endpoints = ["Microsoft.KeyVault", "Microsoft.Storage"]
    }
    pe = {
      name                              = "snet-pe"
      address_prefix                    = "10.20.2.0/24"
      nsg_name                          = "nsg-pe"
      private_endpoint_network_policies = "Enabled"
    }
    apim = {
      name              = "snet-apim"
      address_prefix    = "10.20.3.0/24"
      nsg_name          = "nsg-apim"
      service_endpoints = ["Microsoft.EventHub"]
      inbound_rules = {
        client-https = { priority = 100, port = "443", source = "Internet" }
        management   = { priority = 110, port = "3443", source = "ApiManagement" }
      }
    }
  }
}

run "vnet_and_subnets_follow_inputs" {
  command = plan

  assert {
    condition = (
      azurerm_virtual_network.this.name == "vnet-test" &&
      azurerm_virtual_network.this.resource_group_name == "rg-test" &&
      azurerm_subnet.this["aks"].address_prefixes[0] == "10.20.0.0/24" &&
      length(azurerm_subnet.this) == 3
    )
    error_message = "VNet and subnets are created from the inputs."
  }
}

run "every_subnet_has_an_nsg_and_no_default_outbound" {
  command = plan

  assert {
    condition = (
      length(azurerm_network_security_group.this) == 3 &&
      length(azurerm_subnet_network_security_group_association.this) == 3 &&
      alltrue([for s in azurerm_subnet.this : s.default_outbound_access_enabled == false])
    )
    error_message = "Each subnet gets its own NSG and no implicit internet egress."
  }

  assert {
    condition = (
      azurerm_subnet.this["pe"].private_endpoint_network_policies == "Enabled" &&
      azurerm_subnet.this["aks"].private_endpoint_network_policies == "Disabled"
    )
    error_message = "NSG rules apply to private endpoints only where asked."
  }
}

run "service_endpoints_follow_inputs" {
  command = plan

  assert {
    condition = (
      toset([for e in azurerm_subnet.this["aks"].service_endpoint : e.service]) == toset(["Microsoft.KeyVault", "Microsoft.Storage"]) &&
      toset([for e in azurerm_subnet.this["apim"].service_endpoint : e.service]) == toset(["Microsoft.EventHub"]) &&
      length(azurerm_subnet.this["pe"].service_endpoint) == 0
    )
    error_message = "Each subnet gets exactly its listed service endpoints."
  }
}

run "inbound_rules_land_on_their_subnet_nsg_only" {
  command = plan

  assert {
    condition = (
      toset(keys(azurerm_network_security_rule.inbound)) == toset(["apim/client-https", "apim/management"]) &&
      azurerm_network_security_rule.inbound["apim/management"].destination_port_range == "3443" &&
      azurerm_network_security_rule.inbound["apim/management"].source_address_prefix == "ApiManagement" &&
      alltrue([for r in azurerm_network_security_rule.inbound : r.network_security_group_name == "nsg-apim"])
    )
    error_message = "Rules are created only on the NSG of the subnet that lists them."
  }
}

run "no_route_table_by_default" {
  command = plan

  assert {
    condition     = length(azurerm_route_table.egress) == 0 && length(azurerm_subnet_route_table_association.egress) == 0
    error_message = "No route table without a firewall."
  }
}

run "route_table_sends_listed_subnets_to_the_firewall" {
  command = plan

  variables {
    route_table = { name = "rt-test", firewall_private_ip = "10.0.0.4", subnet_keys = ["aks"] }
  }

  assert {
    condition = (
      azurerm_route_table.egress[0].name == "rt-test" &&
      azurerm_route_table.egress[0].bgp_route_propagation_enabled == false &&
      one(azurerm_route_table.egress[0].route).next_hop_in_ip_address == "10.0.0.4" &&
      keys(azurerm_subnet_route_table_association.egress) == ["aks"]
    )
    error_message = "Default route to the firewall for the listed subnets only."
  }
}

run "rejects_a_public_range" {
  command = plan

  variables {
    address_space = "20.0.0.0/22"
  }

  expect_failures = [var.address_space]
}

run "rejects_a_bad_firewall_ip" {
  command = plan

  variables {
    route_table = { name = "rt-test", firewall_private_ip = "fw.example", subnet_keys = ["aks"] }
  }

  expect_failures = [var.route_table]
}
