variables {
  zone            = "nonprod"
  environment     = "dev"
  location        = "eastus"
  subscription_id = "00000000-0000-0000-0000-000000000001"
}

run "zone_names_follow_caf" {
  command = plan

  assert {
    condition = (
      output.zone.resource_group == "rg-aiplat-shared-nonprod-eus" &&
      output.zone.state_storage == "staiplattfnonprodeus" &&
      output.zone.container_registry == "craiplatnonprodeus" &&
      output.zone.log_analytics == "log-aiplat-nonprod-eus" &&
      output.zone.action_group == "ag-aiplat-nonprod-eus" &&
      output.zone.budget == "budget-aiplat-nonprod" &&
      output.zone.diagnostic_setting == "diag-aiplat-nonprod-eus"
    )
    error_message = "Zone names do not match the naming table."
  }
}

run "env_names_follow_caf" {
  command = plan

  assert {
    condition = (
      output.env.resource_group == "rg-aiplat-dev-eus" &&
      output.env.aks_node_group == "rg-aiplat-aksnodes-dev-eus" &&
      output.env.vnet == "vnet-aiplat-dev-eus" &&
      output.env.subnets == { aks_system = "snet-aks-system", aks_user = "snet-aks-user", private_endpoints = "snet-private-endpoints", apim = "snet-apim" } &&
      output.env.nsgs["aks_system"] == "nsg-aiplat-akssystem-dev-eus" &&
      output.env.nsgs["private_endpoints"] == "nsg-aiplat-privateendpoints-dev-eus" &&
      output.env.app_insights == "appi-aiplat-dev-eus"
    )
    error_message = "Network and group names do not match the naming table."
  }

  assert {
    condition = (
      output.env.key_vault == "kv-aiplat-dev-eus" &&
      output.env.event_hubs_namespace == "evhns-aiplat-dev-eus" &&
      output.env.event_hubs == { mcp_exchanges = "evh-mcp-exchanges", llm_requests = "evh-llm-requests" } &&
      output.env.evidence_storage == "staiplatevdeveus" &&
      output.env.openai == "oai-aiplat-dev-eus" &&
      output.env.apim == "apim-aiplat-dev-eus" &&
      output.env.apim_public_ip == "pip-aiplat-apim-dev-eus" &&
      output.env.aks == "aks-aiplat-dev-eus" &&
      output.env.identities == { aks = "id-aiplat-aks-dev-eus", aks_kubelet = "id-aiplat-akskubelet-dev-eus", mcp_gateway = "id-aiplat-mcpgateway-dev-eus", log_ingest = "id-aiplat-logingest-dev-eus", apim = "id-aiplat-apim-dev-eus" }
    )
    error_message = "Data, APIM or AKS names do not match the naming table."
  }

  assert {
    condition = (
      output.env.platform_api == "aiplat-platform-api-dev" &&
      output.env.platform_api_uri == "api://aiplat-platform-api-dev" &&
      output.env.vdi_client == "aiplat-vdi-client-dev" &&
      output.env.mcp_gateway_api == "aiplat-mcp-gateway-dev" &&
      output.env.mcp_gateway_api_uri == "api://aiplat-mcp-gateway-dev" &&
      output.env.token_exchange_credential == "apim-token-exchange" &&
      output.env.res_group_prefix == "RES-AIPLAT-DEV" &&
      format(output.env.alert_format, "apim5xx") == "alert-aiplat-apim5xx-dev-eus"
    )
    error_message = "Entra or alert names do not match the naming table."
  }
}

run "ids_are_built_from_names" {
  command = plan

  assert {
    condition = (
      output.ids.zone.log_analytics == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-shared-nonprod-eus/providers/Microsoft.OperationalInsights/workspaces/log-aiplat-nonprod-eus" &&
      output.ids.env.subnets["apim"] == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-apim" &&
      output.ids.env.event_hubs["llm_requests"] == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.EventHub/namespaces/evhns-aiplat-dev-eus/eventhubs/evh-llm-requests" &&
      endswith(output.ids.env.outbox_container, "/storageAccounts/staiplatevdeveus/blobServices/default/containers/outbox") &&
      output.ids.env.identities.apim == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-aiplat-apim-dev-eus"
    )
    error_message = "IDs are not built from the names."
  }
}

run "zone_callers_get_no_environment_names" {
  command = plan

  variables {
    environment = null
  }

  assert {
    condition     = output.env == null && output.ids.env == null && output.zone.log_analytics == "log-aiplat-nonprod-eus"
    error_message = "A zone-scoped caller must not be able to reach environment names."
  }
}

run "uat_shares_the_zone_and_differs_from_dev" {
  command = plan

  variables {
    environment = "uat"
  }

  assert {
    condition = (
      output.zone.container_registry == "craiplatnonprodeus" &&
      output.env.resource_group == "rg-aiplat-uat-eus" &&
      output.env.apim == "apim-aiplat-uat-eus" &&
      output.env.evidence_storage == "staiplatevuateus" &&
      output.env.platform_api == "aiplat-platform-api-uat" &&
      output.env.mcp_gateway_api_uri == "api://aiplat-mcp-gateway-uat" &&
      output.env.res_group_prefix == "RES-AIPLAT-UAT" &&
      output.env.identities.apim == "id-aiplat-apim-uat-eus"
    )
    error_message = "UAT shares zone resources and has its own environment names."
  }
}

run "prod_shares_nothing_with_nonprod" {
  command = plan

  variables {
    zone        = "prod"
    environment = "prod"
  }

  assert {
    condition = (
      output.zone.resource_group == "rg-aiplat-shared-prod-eus" &&
      output.zone.state_storage == "staiplattfprodeus" &&
      output.env.resource_group == "rg-aiplat-prod-eus" &&
      output.env.key_vault == "kv-aiplat-prod-eus"
    )
    error_message = "Production has its own zone and environment names (plan D5)."
  }
}

run "unique_token_changes_only_global_names" {
  command = plan

  variables {
    unique_token = "x1"
  }

  assert {
    condition = (
      output.env.key_vault == "kv-aiplat-dev-eus-x1" &&
      output.env.evidence_storage == "staiplatevdeveusx1" &&
      output.zone.container_registry == "craiplatnonprodeusx1" &&
      output.env.vnet == "vnet-aiplat-dev-eus" &&
      output.env.aks == "aks-aiplat-dev-eus"
    )
    error_message = "The token is appended to globally unique names only."
  }
}

run "rejects_an_environment_outside_the_zone" {
  command = plan

  variables {
    zone        = "prod"
    environment = "dev"
  }

  expect_failures = [var.environment]
}

run "rejects_unknown_region" {
  command = plan

  variables {
    location = "northeurope"
  }

  expect_failures = [var.location]
}

run "rejects_storage_names_over_24_characters" {
  command = plan

  variables {
    workload     = "aiplatform"
    unique_token = "ab12"
  }

  expect_failures = [output.zone, output.env]
}

run "log_pipeline_names" {
  command = plan

  variables {
    environment = "dev"
  }

  assert {
    condition = (
      output.env.log_consumer_group == "log-ingest" &&
      output.env.log_checkpoints_container == "log-checkpoints" &&
      output.env.log_quarantine_container == "log-quarantine" &&
      output.env.log_dcr == "dcr-aiplat-logs-dev-eus" &&
      output.zone.log_tables.edge == "AiplatEdge_CL" &&
      output.ids.env.log_dcr == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Insights/dataCollectionRules/dcr-aiplat-logs-dev-eus" &&
      output.ids.env.log_containers.checkpoints == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Storage/storageAccounts/staiplatevdeveus/blobServices/default/containers/log-checkpoints"
    )
    error_message = "Log pipeline names follow the CAF pattern and build their IDs."
  }
}
