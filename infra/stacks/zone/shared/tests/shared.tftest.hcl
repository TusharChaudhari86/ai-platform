# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = module.log_analytics.azurerm_log_analytics_workspace.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-shared-nonprod-eus/providers/Microsoft.OperationalInsights/workspaces/log-aiplat-nonprod-eus"
  }
}

override_resource {
  target          = module.container_registry[0].azurerm_container_registry.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-shared-nonprod-eus/providers/Microsoft.ContainerRegistry/registries/craiplatnonprodeus"
  }
}

override_resource {
  target          = module.cost_alerting.azurerm_monitor_action_group.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-shared-nonprod-eus/providers/Microsoft.Insights/actionGroups/ag-aiplat-nonprod-eus"
  }
}

variables {
  subscription_id     = "00000000-0000-0000-0000-000000000001"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
  zone                = "nonprod"
  environments        = ["dev", "uat"]
  location            = "eastus"
  tags                = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  operator_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  operator_ips        = ["203.0.113.10"]
  alert_email         = "owner@contoso.com"
  monthly_budget      = 150
  budget_start_date   = "2026-12-01"
}

run "zone_resources_live_in_the_shared_group" {
  command = plan

  assert {
    condition = (
      module.log_analytics.name == "log-aiplat-nonprod-eus" &&
      module.container_registry[0].name == "craiplatnonprodeus" &&
      module.cost_alerting.action_group_id == "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-shared-nonprod-eus/providers/Microsoft.Insights/actionGroups/ag-aiplat-nonprod-eus" &&
      module.naming.zone.resource_group == "rg-aiplat-shared-nonprod-eus"
    )
    error_message = "Workspace, registry and action group carry the zone's names."
  }
}

run "registry_and_state_account_send_audit_logs_by_default" {
  command = plan

  assert {
    condition = (
      toset(keys(output.diagnostics)) == toset(["registry", "state_blobs", "activity_log"]) &&
      toset(output.diagnostics["state_blobs"]) == toset(["StorageWrite", "StorageDelete"])
    )
    error_message = "By default the registry and the state account's blobs send audit logs."
  }
}

run "standard_registry_takes_no_ip_rules" {
  command = plan

  variables {
    registry_sku = "Standard"
    diagnostic_log_categories = {
      registry    = ["ContainerRegistryLoginEvents"]
      state_blobs = []
    }
    activity_log_categories = []
  }

  assert {
    condition     = keys(output.diagnostics) == ["registry"] && tolist(output.diagnostics["registry"]) == tolist(["ContainerRegistryLoginEvents"])
    error_message = "Standard registry plans without IP rules; empty category lists send nothing."
  }
}

run "prod_zone_gets_its_own_names" {
  command = plan

  variables {
    zone         = "prod"
    environments = ["prod"]
  }

  assert {
    condition     = module.log_analytics.name == "log-aiplat-prod-eus" && module.container_registry[0].name == "craiplatprodeus"
    error_message = "Production has its own workspace and registry."
  }
}

run "log_tables_functions_workbook_and_activity_log" {
  command = plan

  assert {
    condition = (
      length(module.log_tables.functions) == 10 &&
      module.log_schema.tables.edge.name == "AiplatEdge_CL" &&
      contains(keys(module.monitoring.diagnostics), "activity_log")
    )
    error_message = "Log tables, functions and the Activity Log setting are part of the zone."
  }
}

run "no_registry_when_disabled" {
  command = plan

  variables {
    container_registry_enabled = false
  }

  assert {
    condition     = length(module.container_registry) == 0 && output.container_registry == null && toset(keys(output.diagnostics)) == toset(["state_blobs", "activity_log"])
    error_message = "With container_registry_enabled = false there is no registry, no registry output and no registry diagnostics."
  }
}
