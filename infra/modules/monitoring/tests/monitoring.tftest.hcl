# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  log_analytics_workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-shared/providers/Microsoft.OperationalInsights/workspaces/log-test"
  diagnostic_setting_name    = "diag-test"
  diagnostics = {
    key_vault = {
      target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.KeyVault/vaults/kv-test"
      log_categories     = ["AuditEvent"]
    }
    aks = {
      target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ContainerService/managedClusters/aks-test"
      log_categories     = []
    }
  }
  alert_name_format         = "alert-aiplat-%s-dev-eus"
  alert_resource_group_name = "rg-test"
  action_group_id           = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-shared/providers/Microsoft.Insights/actionGroups/ag-test"
  alerts = {
    apim-5xx = {
      scope            = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.ApiManagement/service/apim-test"
      description      = "APIM returned more than 5 server errors in 5 minutes."
      metric_namespace = "Microsoft.ApiManagement/service"
      metric_name      = "Requests"
      aggregation      = "Total"
      threshold        = 5
      dimension        = { name = "GatewayResponseCodeCategory", values = ["5XX"] }
    }
    eh-throttled = {
      scope            = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.EventHub/namespaces/evhns-test"
      description      = "Event Hubs throttled audit writes."
      metric_namespace = "Microsoft.EventHub/namespaces"
      metric_name      = "ThrottledRequests"
      aggregation      = "Total"
      threshold        = 0
    }
  }
}

run "only_resources_with_categories_send_logs" {
  command = plan

  assert {
    condition = (
      keys(azurerm_monitor_diagnostic_setting.this) == ["key_vault"] &&
      azurerm_monitor_diagnostic_setting.this["key_vault"].name == "diag-test" &&
      endswith(azurerm_monitor_diagnostic_setting.this["key_vault"].log_analytics_workspace_id, "/workspaces/log-test") &&
      [for l in azurerm_monitor_diagnostic_setting.this["key_vault"].enabled_log : l.category] == ["AuditEvent"]
    )
    error_message = "Empty lists send nothing; only listed categories go to the workspace."
  }
}

run "alerts_are_named_and_notify_the_action_group" {
  command = plan

  assert {
    condition = (
      azurerm_monitor_metric_alert.this["apim-5xx"].name == "alert-aiplat-apim5xx-dev-eus" &&
      azurerm_monitor_metric_alert.this["eh-throttled"].name == "alert-aiplat-ehthrottled-dev-eus" &&
      one(azurerm_monitor_metric_alert.this["apim-5xx"].criteria).dimension[0].values[0] == "5XX" &&
      length(one(azurerm_monitor_metric_alert.this["eh-throttled"].criteria).dimension) == 0 &&
      alltrue([for a in azurerm_monitor_metric_alert.this : endswith(one(a.action).action_group_id, "/actionGroups/ag-test")])
    )
    error_message = "Alert names follow the format; every alert notifies the action group."
  }
}

run "alerts_without_an_action_group_are_rejected" {
  command = plan

  variables {
    action_group_id = null
  }

  expect_failures = [azurerm_monitor_metric_alert.this]
}
