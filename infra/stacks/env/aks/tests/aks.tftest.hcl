# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = module.aks.azurerm_user_assigned_identity.kubelet
  override_during = plan
  values = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aiplat-akskubelet-dev-eus"
    client_id    = "00000000-0000-0000-0000-0000000000f1"
    principal_id = "00000000-0000-0000-0000-0000000000f2"
  }
}

override_resource {
  target          = module.aks.azurerm_user_assigned_identity.control_plane
  override_during = plan
  values = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aiplat-aks-dev-eus"
    principal_id = "00000000-0000-0000-0000-0000000000f3"
  }
}

override_resource {
  target          = module.aks.azurerm_kubernetes_cluster.this
  override_during = plan
  values = {
    id              = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ContainerService/managedClusters/aks-aiplat-dev-eus"
    oidc_issuer_url = "https://eastus.oic.prod-aks.azure.com/tenant/cluster/"
  }
}

override_resource {
  target          = module.mcp_gateway_identity[0].azurerm_user_assigned_identity.this
  override_during = plan
  values = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aiplat-mcpgateway-dev-eus"
    client_id    = "00000000-0000-0000-0000-0000000000f4"
    principal_id = "00000000-0000-0000-0000-0000000000f5"
  }
}

variables {
  subscription_id             = "00000000-0000-0000-0000-000000000001"
  tenant_id                   = "00000000-0000-0000-0000-000000000002"
  zone                        = "nonprod"
  environments                = ["dev", "uat"]
  environment                 = "dev"
  location                    = "eastus"
  tags                        = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  operator_object_ids         = ["00000000-0000-0000-0000-0000000000a1"]
  operator_ips                = ["203.0.113.10"]
  kubernetes_version          = "1.36"
  mcp_gateway_namespace       = "mcp-gateway"
  mcp_gateway_service_account = "mcp-gateway"
}

run "cluster_and_workload_identity_carry_the_environment_names" {
  command = plan

  assert {
    condition = (
      output.aks.name == "aks-aiplat-dev-eus" &&
      output.aks.resource_group == "rg-aiplat-dev-eus" &&
      output.mcp_gateway_identity.client_id == "00000000-0000-0000-0000-0000000000f4" &&
      output.alerts == ["alert-aiplat-aksnodenotready-dev-eus"]
    )
    error_message = "Cluster, mcp-gateway identity and node alert follow the naming table."
  }
}

run "dev_values_plan_cleanly" {
  command = plan

  variables {
    aks_sku_tier               = "Free"
    system_node_pool           = { vm_size = "Standard_D2als_v6", min_count = 1, max_count = 2, os_disk_size_gb = 30 }
    user_node_pool             = null
    run_command_enabled        = true
    container_insights_enabled = false
    diagnostic_log_categories  = []
  }

  assert {
    condition     = output.aks.name == "aks-aiplat-dev-eus"
    error_message = "DEV's cheap values are accepted."
  }
}

run "uat_gets_its_own_cluster" {
  command = plan

  variables {
    environment = "uat"
  }

  assert {
    condition     = output.aks.name == "aks-aiplat-uat-eus"
    error_message = "UAT does not collide with DEV."
  }
}

run "alerts_can_be_turned_off" {
  command = plan

  variables {
    alerts_enabled = false
  }

  assert {
    condition     = length(output.alerts) == 0
    error_message = "alerts_enabled = false creates no alert rules (DEV)."
  }
}

run "a_user_node_pool_needs_the_aks_user_subnet" {
  command = plan

  variables {
    subnets = ["aks_system", "apim"]
    user_node_pool = {
      vm_size         = "Standard_D2as_v5"
      min_count       = 1
      max_count       = 1
      os_disk_size_gb = 64
    }
  }

  expect_failures = [var.user_node_pool]
}

run "mcp_gateway_identity_can_wait_for_the_service" {
  command = plan

  variables {
    mcp_gateway_identity_enabled = false
  }

  assert {
    condition     = output.mcp_gateway_identity == null
    error_message = "Without the real mcp-gateway, no workload identity or rights are created."
  }
}

run "log_ingest_identity_reads_hubs_writes_evidence_and_posts_logs" {
  command = plan

  variables {
    log_ingest_identity_enabled = true
  }

  assert {
    condition = (
      module.log_ingest_identity[0].name == "id-aiplat-logingest-dev-eus" &&
      length(module.log_ingest_identity[0].role_assignments) == 9 &&
      module.log_ingest_identity[0].role_assignments["log_ingestion"].role == "Monitoring Metrics Publisher" &&
      endswith(module.log_ingest_identity[0].role_assignments["log_ingestion"].scope, "/dataCollectionRules/dcr-aiplat-logs-dev-eus")
    )
    error_message = "log-ingest gets exactly its nine rights."
  }
}

run "log_ingest_identity_off_by_default" {
  command = plan

  assert {
    condition     = output.log_ingest_identity == null
    error_message = "No identity until the service is deployed."
  }
}
