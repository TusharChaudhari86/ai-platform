mock_provider "azurerm" {
  mock_data "azurerm_virtual_network" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v" }
  }
  mock_data "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s" }
  }
  mock_data "azurerm_route_table" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/routeTables/r" }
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
  mock_resource "azurerm_redhat_openshift_cluster" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.RedHatOpenShift/openShiftClusters/aro" }
  }
}

mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { output = { properties = { clusterProfile = { oidcIssuer = "https://issuer.example.test/abc/" } } } }
  }
}

variables {
  zone                        = "nonprod"
  location                    = "eastus"
  unique_suffix               = "acme"
  environments                = ["dev", "uat"]
  cluster                     = { domain = "aiplat-nonprod", version = "4.19.20" }
  resource_provider_object_id = "00000000-0000-0000-0000-0000000000f1"
  tags                        = { owner = "ai-platform" }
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
