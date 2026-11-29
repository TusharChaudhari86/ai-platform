mock_provider "azurerm" {}

variables {
  names = {
    spoke_vnet     = "vnet-aiplat-nonprod-spoke-eus"
    aks_route      = "rt-aiplat-nonprod-aks-eus"
    subnet_system  = "snet-aks-system"
    subnet_user    = "snet-aks-user"
    subnet_private = "snet-private-endpoints"
  }
  location            = "eastus"
  resource_group_name = "rg-aiplat-nonprod-landing-eus"
  network = {
    address_space                 = ["10.40.0.0/22"]
    aks_system_subnet_cidr        = "10.40.0.0/24"
    aks_user_subnet_cidr          = "10.40.1.0/24"
    private_endpoints_subnet_cidr = "10.40.2.0/26"
    egress_next_hop_ip            = "10.0.0.4"
  }
  tags = { owner = "ai-platform" }
}

run "aks_subnets_egress_only_through_the_firewall" {
  command = plan

  assert {
    condition = (
      !azurerm_subnet.aks_system.default_outbound_access_enabled &&
      !azurerm_subnet.aks_user.default_outbound_access_enabled &&
      !azurerm_subnet.private_endpoints.default_outbound_access_enabled
    )
    error_message = "No subnet may have default outbound access."
  }

  assert {
    condition = (
      toset(keys(azurerm_subnet_route_table_association.aks)) == toset(["system", "user"]) &&
      !azurerm_route_table.aks.bgp_route_propagation_enabled &&
      one(azurerm_route_table.aks.route).address_prefix == "0.0.0.0/0" &&
      one(azurerm_route_table.aks.route).next_hop_in_ip_address == "10.0.0.4"
    )
    error_message = "Both AKS subnets must send all egress to the firewall without learned routes."
  }
}

run "private_endpoints_accept_only_private_https_and_amqp" {
  command = plan

  assert {
    condition = one([
      for rule in azurerm_network_security_group.private_endpoints.security_rule : rule.destination_port_ranges if rule.access == "Allow"
    ]) == toset(["443", "5671", "5672"])
    error_message = "Private endpoint subnet must allow only 443 and AMQP."
  }
}

run "rejects_small_aks_subnet" {
  command = plan

  variables {
    network = {
      address_space                 = ["10.40.0.0/22"]
      aks_system_subnet_cidr        = "10.40.0.0/24"
      aks_user_subnet_cidr          = "10.40.1.0/27"
      private_endpoints_subnet_cidr = "10.40.2.0/26"
      egress_next_hop_ip            = "10.0.0.4"
    }
  }

  expect_failures = [var.network]
}
