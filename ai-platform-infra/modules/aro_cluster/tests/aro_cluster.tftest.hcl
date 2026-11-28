mock_provider "azurerm" {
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
    defaults = {
      output = { properties = { clusterProfile = { oidcIssuer = "https://issuer.example.test/abc/" } } }
    }
  }
}

variables {
  name                = "aro-aiplat-nonprod-eus"
  location            = "eastus"
  resource_group_name = "rg-aiplat-nonprod-cluster-eus"
  cluster = {
    domain                      = "aiplat-nonprod"
    version                     = "4.19.20"
    managed_resource_group_name = "rg-aiplat-nonprod-aro-managed-eus"
  }
  network = {
    vnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v"
    master_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/m"
    worker_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/w"
    route_table_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/routeTables/r"
  }
  resource_provider_object_id = "00000000-0000-0000-0000-0000000000f1"
  tags                        = { owner = "ai-platform" }
}

run "private_managed_identity_cluster" {
  command = apply

  assert {
    condition = (
      azurerm_redhat_openshift_cluster.this.api_server_profile[0].visibility == "Private" &&
      azurerm_redhat_openshift_cluster.this.ingress_profile[0].visibility == "Private" &&
      azurerm_redhat_openshift_cluster.this.network_profile[0].outbound_type == "UserDefinedRouting" &&
      azurerm_redhat_openshift_cluster.this.cluster_profile[0].fips_enabled &&
      length(azurerm_redhat_openshift_cluster.this.service_principal) == 0
    )
    error_message = "Cluster must be private, route through the firewall, FIPS by default and use managed identities."
  }

  assert {
    condition     = length(azurerm_redhat_openshift_cluster.this.platform_workload_identity_profile[0].platform_workload_identity) == 8
    error_message = "All eight operator identities must be attached."
  }

  assert {
    condition     = output.oidc_issuer_url == "https://issuer.example.test/abc/"
    error_message = "OIDC issuer must come from the ARM API."
  }
}

run "role_scopes_follow_microsoft_table" {
  command = plan

  assert {
    condition     = length(azurerm_role_assignment.operator) == 15 && length(azurerm_role_assignment.cluster_federation) == 8
    error_message = "Expect 15 operator assignments and one federation assignment per operator."
  }

  assert {
    condition = (
      !contains(keys(azurerm_role_assignment.operator), "disk-csi-driver|vnet") &&
      azurerm_role_assignment.operator["image-registry|vnet"].role_definition_name == "Azure Red Hat OpenShift Image Registry Operator" &&
      azurerm_role_assignment.resource_provider["vnet"].role_definition_name == "Network Contributor"
    )
    error_message = "Role scopes must match the managed identity table."
  }
}

run "rejects_too_few_workers" {
  command = plan

  variables {
    nodes = { worker_count = 2 }
  }

  expect_failures = [var.nodes]
}
