# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  subscription_id     = "00000000-0000-0000-0000-000000000001"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
  zone                = "nonprod"
  environments        = ["dev", "uat"]
  environment         = "dev"
  location            = "eastus"
  tags                = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  operator_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  operator_ips        = ["203.0.113.10"]
  vnet_address_space  = "10.20.0.0/22"
}

run "group_and_network_carry_the_environment_names" {
  command = plan

  assert {
    condition = (
      azurerm_resource_group.env.name == "rg-aiplat-dev-eus" &&
      azurerm_resource_group.env.tags["env"] == "dev" &&
      module.network.vnet_name == "vnet-aiplat-dev-eus"
    )
    error_message = "The environment group and VNet follow the naming table."
  }
}

run "range_splits_into_four_subnets" {
  command = plan

  assert {
    condition = (
      output.subnets["aks_system"] == "10.20.0.0/24" &&
      output.subnets["aks_user"] == "10.20.1.0/24" &&
      output.subnets["private_endpoints"] == "10.20.2.0/24" &&
      output.subnets["apim"] == "10.20.3.0/24" &&
      output.aks_outbound_type == "loadBalancer"
    )
    error_message = "Four equal subnets; without a firewall AKS uses its load balancer."
  }
}

run "only_listed_subnets_are_created_and_keep_their_ranges" {
  command = plan

  variables {
    subnets = ["aks_system", "apim"]
  }

  assert {
    condition = (
      output.subnets == { aks_system = "10.20.0.0/24", apim = "10.20.3.0/24" }
    )
    error_message = "DEV creates only the AKS system and APIM subnets (and their NSGs), at the same ranges as with all four."
  }
}

run "rejects_dropping_a_required_subnet" {
  command = plan

  variables {
    subnets = ["aks_system"]
  }

  expect_failures = [var.subnets]
}

run "firewall_switches_aks_to_user_defined_routing" {
  command = plan

  variables {
    firewall_private_ip = "10.0.0.4"
  }

  assert {
    condition     = output.aks_outbound_type == "userDefinedRouting"
    error_message = "With a firewall, AKS egress is routed to it."
  }
}

run "uat_gets_its_own_names" {
  command = plan

  variables {
    environment        = "uat"
    vnet_address_space = "10.20.8.0/22"
  }

  assert {
    condition     = azurerm_resource_group.env.name == "rg-aiplat-uat-eus" && module.network.vnet_name == "vnet-aiplat-uat-eus" && output.subnets["apim"] == "10.20.11.0/24"
    error_message = "UAT does not collide with DEV."
  }
}

run "rejects_a_range_inside_the_aks_ranges" {
  command = plan

  variables {
    vnet_address_space = "192.168.0.0/22"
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
