resource "azurerm_redhat_openshift_cluster" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  cluster_profile {
    domain                      = var.cluster.domain
    version                     = var.cluster.version
    fips_enabled                = var.cluster.fips_enabled
    managed_resource_group_name = var.cluster.managed_resource_group_name
    pull_secret                 = var.pull_secret
  }

  network_profile {
    pod_cidr                                     = var.cluster.pod_cidr
    service_cidr                                 = var.cluster.service_cidr
    outbound_type                                = "UserDefinedRouting"
    preconfigured_network_security_group_enabled = false
  }

  main_profile {
    vm_size                    = var.nodes.master_vm_size
    subnet_id                  = var.network.master_subnet_id
    encryption_at_host_enabled = var.nodes.encryption_at_host_enabled
  }

  worker_profile {
    vm_size                    = var.nodes.worker_vm_size
    disk_size_gb               = var.nodes.worker_disk_size_gb
    node_count                 = var.nodes.worker_count
    subnet_id                  = var.network.worker_subnet_id
    encryption_at_host_enabled = var.nodes.encryption_at_host_enabled
  }

  api_server_profile {
    visibility = "Private"
  }

  ingress_profile {
    visibility = "Private"
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  platform_workload_identity_profile {
    dynamic "platform_workload_identity" {
      for_each = azurerm_user_assigned_identity.operator

      content {
        name        = platform_workload_identity.key
        identity_id = platform_workload_identity.value.id
      }
    }
  }

  lifecycle {
    # Worker machine sets are owned by OpenShift GitOps after creation.
    ignore_changes = [worker_profile[0].node_count]
  }

  depends_on = [
    azurerm_role_assignment.operator,
    azurerm_role_assignment.cluster_federation,
    azurerm_role_assignment.resource_provider,
  ]
}

# azurerm does not export the OIDC issuer; read it from the ARM API.
data "azapi_resource" "cluster" {
  type                   = "Microsoft.RedHatOpenShift/openShiftClusters@2025-07-25"
  resource_id            = azurerm_redhat_openshift_cluster.this.id
  response_export_values = ["properties.clusterProfile.oidcIssuer"]
}
