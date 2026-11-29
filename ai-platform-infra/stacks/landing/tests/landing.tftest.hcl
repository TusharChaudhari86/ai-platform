mock_provider "azurerm" {
  mock_resource "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s" }
  }
  mock_resource "azurerm_log_analytics_workspace" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/log" }
  }
  mock_resource "azurerm_container_registry" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerRegistry/registries/cr" }
  }
  mock_data "azurerm_container_registry" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerRegistry/registries/cr" }
  }
}

variables {
  zone          = "prod"
  location      = "eastus"
  unique_suffix = "acme"
  network = {
    address_space                 = ["10.50.0.0/22"]
    aks_system_subnet_cidr        = "10.50.0.0/24"
    aks_user_subnet_cidr          = "10.50.1.0/24"
    private_endpoints_subnet_cidr = "10.50.2.0/26"
    egress_next_hop_ip            = "10.0.0.4"
  }
  registry = { mode = "create", primary_location = "eastus", geo_replication_locations = ["westus"] }
  tags     = { owner = "ai-platform" }
}

run "primary_region_creates_private_geo_replicated_registry" {
  command = plan

  assert {
    condition = (
      azurerm_container_registry.this[0].name == "craiplatprodacme" &&
      azurerm_container_registry.this[0].sku == "Premium" &&
      !azurerm_container_registry.this[0].admin_enabled &&
      !azurerm_container_registry.this[0].public_network_access_enabled &&
      length(azurerm_container_registry.this[0].georeplications) == 1 &&
      azurerm_container_registry.this[0].role_assignment_mode == "LegacyRegistryPermissions"
    )
    error_message = "Primary region owns one private, geo-replicated Premium registry without admin user."
  }

  assert {
    condition     = !azurerm_log_analytics_workspace.this[0].local_authentication_enabled && !azurerm_application_insights.this.local_authentication_enabled
    error_message = "Telemetry accepts Entra-authenticated ingestion only."
  }
}

run "secondary_region_reuses_the_registry" {
  command = plan

  variables {
    location = "westus"
    registry = { mode = "replica", primary_location = "eastus" }
  }

  assert {
    condition     = length(azurerm_container_registry.this) == 0 && data.azurerm_container_registry.primary[0].name == "craiplatprodacme" && azurerm_private_endpoint.registry.name == "pe-craiplatprodacme-wus"
    error_message = "Secondary region adds only a local private endpoint to the primary registry."
  }
}

run "aks_control_plane_identity_has_network_rights_only_on_cluster_network" {
  command = plan

  assert {
    condition = (
      azurerm_user_assigned_identity.aks_control_plane.name == "id-aiplat-prod-aks-eus" &&
      toset(keys(azurerm_role_assignment.aks_network)) == toset(["spoke_vnet", "route_table"]) &&
      alltrue([for a in azurerm_role_assignment.aks_network : a.role_definition_name == "Network Contributor" && a.principal_type == "ServicePrincipal"])
    )
    error_message = "Control-plane identity gets Network Contributor on the spoke VNet (zone link, subnets) and the route table, nothing wider."
  }
}
