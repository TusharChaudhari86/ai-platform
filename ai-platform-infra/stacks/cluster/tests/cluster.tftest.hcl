mock_provider "azurerm" {
  mock_data "azurerm_virtual_network" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v" }
  }
  mock_data "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s" }
  }
  mock_data "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/cp"
      principal_id = "00000000-0000-0000-0000-0000000000c1"
    }
  }
  mock_data "azurerm_container_registry" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerRegistry/registries/cr" }
  }
  mock_data "azurerm_key_vault" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.KeyVault/vaults/kv" }
  }
  mock_data "azurerm_eventhub" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.EventHub/namespaces/ns/eventhubs/h" }
  }
  mock_data "azurerm_storage_account" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/st" }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id"
      principal_id = "00000000-0000-0000-0000-0000000000e1"
    }
  }
  mock_resource "azurerm_kubernetes_cluster" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerService/managedClusters/aks"
      oidc_issuer_url = "https://eastus.oic.prod-aks.azure.com/tenant/abc/"
    }
  }
  mock_resource "azurerm_kubernetes_cluster_node_pool" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ContainerService/managedClusters/aks/agentPools/user" }
  }
}

variables {
  zone                      = "nonprod"
  location                  = "eastus"
  unique_suffix             = "acme"
  environments              = ["dev", "uat"]
  registry_primary_location = "eastus"
  cluster = {
    kubernetes_version     = "1.33"
    private_dns_zone_id    = "/subscriptions/00000000-0000-0000-0000-0000000000aa/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.eastus.azmk8s.io"
    admin_group_object_ids = ["00000000-0000-0000-0000-0000000000ad"]
  }
  tags = { owner = "ai-platform" }
}

run "two_workloads_per_hosted_environment_in_own_namespace" {
  command = apply

  assert {
    condition     = toset(keys(module.workload_identity)) == toset(["dev|mcp-gateway", "dev|first-party-ingest", "uat|mcp-gateway", "uat|first-party-ingest"])
    error_message = "Each hosted environment gets a gateway and an ingest identity."
  }

  assert {
    condition = (
      module.workload_identity["uat|mcp-gateway"].principal_id != "" &&
      length(local.workloads["dev|mcp-gateway"].roles) == 4 &&
      length(local.workloads["dev|first-party-ingest"].roles) == 2
    )
    error_message = "Gateway holds vault, hub, outbox and evidence rights; ingest holds vault and its hub only."
  }
}

run "environments_never_share_identities_or_resources" {
  command = plan

  assert {
    condition = (
      local.workloads["dev|mcp-gateway"].identity_name == "id-aiplat-dev-mcp-gateway-eus" &&
      local.workloads["uat|mcp-gateway"].identity_name == "id-aiplat-uat-mcp-gateway-eus" &&
      data.azurerm_key_vault.env["dev"].name != data.azurerm_key_vault.env["uat"].name &&
      strcontains(local.workloads["uat|mcp-gateway"].roles.evidence.scope, "/containers/evidence")
    )
    error_message = "DEV and UAT identities and their scopes must be separate."
  }
}

run "cluster_uses_landing_identity_network_and_registry_by_name" {
  command = plan

  assert {
    condition = (
      module.aks.kubelet_identity != null &&
      data.azurerm_user_assigned_identity.control_plane.name == "id-aiplat-nonprod-aks-eus" &&
      data.azurerm_user_assigned_identity.control_plane.resource_group_name == "rg-aiplat-nonprod-landing-eus" &&
      data.azurerm_subnet.aks["user"].name == "snet-aks-user" &&
      data.azurerm_container_registry.platform.name == "craiplatnonprodacme"
    )
    error_message = "Cluster must find the landing identity, subnets and registry by name."
  }
}

run "west_region_pulls_from_the_east_registry" {
  command = plan

  variables {
    zone         = "prod"
    location     = "westus"
    environments = ["prod"]
  }

  assert {
    condition     = data.azurerm_container_registry.platform.resource_group_name == "rg-aiplat-prod-landing-eus"
    error_message = "One registry per zone, in the primary region's landing group."
  }
}
