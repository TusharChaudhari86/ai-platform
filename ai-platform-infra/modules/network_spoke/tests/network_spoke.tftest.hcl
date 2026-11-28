mock_provider "azurerm" {}

variables {
  names = {
    spoke_vnet     = "vnet-aiplat-nonprod-spoke-eus"
    aro_route      = "rt-aiplat-nonprod-aro-eus"
    subnet_master  = "snet-aro-master"
    subnet_worker  = "snet-aro-worker"
    subnet_private = "snet-private-endpoints"
  }
  location            = "eastus"
  resource_group_name = "rg-aiplat-nonprod-landing-eus"
  network = {
    address_space                 = ["10.40.0.0/22"]
    aro_master_subnet_cidr        = "10.40.0.0/24"
    aro_worker_subnet_cidr        = "10.40.1.0/24"
    private_endpoints_subnet_cidr = "10.40.2.0/26"
    egress_next_hop_ip            = "10.0.0.4"
  }
  tags = { owner = "ai-platform" }
}

run "aro_subnets_meet_cluster_requirements" {
  command = plan

  assert {
    condition = (
      azurerm_subnet.aro_master.private_link_service_network_policies_enabled == false &&
      !azurerm_subnet.aro_master.default_outbound_access_enabled &&
      !azurerm_subnet.aro_worker.default_outbound_access_enabled
    )
    error_message = "ARO master subnet must allow private link services and no subnet may have default outbound access."
  }

  assert {
    condition     = length(azurerm_subnet_route_table_association.aro) == 2 && !azurerm_route_table.aro.bgp_route_propagation_enabled
    error_message = "Both ARO subnets must route through the firewall without learned routes."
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

run "rejects_small_aro_subnet" {
  command = plan

  variables {
    network = {
      address_space                 = ["10.40.0.0/22"]
      aro_master_subnet_cidr        = "10.40.0.0/28"
      aro_worker_subnet_cidr        = "10.40.1.0/24"
      private_endpoints_subnet_cidr = "10.40.2.0/26"
      egress_next_hop_ip            = "10.0.0.4"
    }
  }

  expect_failures = [var.network]
}
