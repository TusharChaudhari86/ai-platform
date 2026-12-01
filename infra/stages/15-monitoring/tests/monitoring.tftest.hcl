# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_monitor_action_group.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Insights/actionGroups/ag-aiplat-dev-platform-api"
  }
}

variables {
  subscription_id   = "00000000-0000-0000-0000-000000000001"
  tenant_id         = "00000000-0000-0000-0000-000000000002"
  environment       = "dev"
  location          = "eastus"
  unique_suffix     = "acme"
  tags              = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  alert_email       = "owner@contoso.com"
  monthly_budget    = 150
  budget_start_date = "2026-12-01"
}

run "every_resource_logs_to_the_shared_workspace_by_default" {
  command = plan

  assert {
    condition = (
      length(azurerm_monitor_diagnostic_setting.this) == 8 &&
      alltrue([for d in azurerm_monitor_diagnostic_setting.this : endswith(d.log_analytics_workspace_id, "/workspaces/log-aiplat-nonprod-eus")]) &&
      endswith(azurerm_monitor_diagnostic_setting.this["evidence_blobs"].target_resource_id, "/storageAccounts/staiplatdevevacme/blobServices/default")
    )
    error_message = "All eight resources log to the zone workspace."
  }
}

run "dev_sends_only_low_volume_categories" {
  command = plan

  variables {
    diagnostic_log_categories = {
      key_vault = ["AuditEvent"]
      aks       = []
    }
  }

  assert {
    condition = (
      keys(azurerm_monitor_diagnostic_setting.this) == ["key_vault"] &&
      [for l in azurerm_monitor_diagnostic_setting.this["key_vault"].enabled_log : l.category] == ["AuditEvent"]
    )
    error_message = "Empty lists send nothing; only listed categories are sent."
  }
}

run "alerts_cover_apim_models_audit_and_nodes" {
  command = plan

  assert {
    condition = (
      toset(keys(azurerm_monitor_metric_alert.this)) == toset(["apim-5xx", "openai-throttled", "event-hubs-throttled", "event-hubs-server-errors", "aks-node-not-ready"]) &&
      one(azurerm_monitor_metric_alert.this["apim-5xx"].criteria).dimension[0].values[0] == "5XX" &&
      one(azurerm_monitor_metric_alert.this["openai-throttled"].criteria).dimension[0].values[0] == "429" &&
      alltrue([for a in azurerm_monitor_metric_alert.this : one(a.action).action_group_id == azurerm_monitor_action_group.this.id])
    )
    error_message = "Five alerts, all to the action group."
  }
}

run "budget_warns_at_80_and_100_percent" {
  command = plan

  assert {
    condition = (
      azurerm_consumption_budget_subscription.this.amount == 150 &&
      toset([for n in azurerm_consumption_budget_subscription.this.notification : "${n.threshold_type}-${n.threshold}"]) == toset(["Actual-80", "Actual-100", "Forecasted-100"]) &&
      azurerm_monitor_action_group.this.email_receiver[0].email_address == "owner@contoso.com"
    )
    error_message = "Budget warns at 80% and 100% actual and 100% forecast, to the alert mailbox."
  }
}

run "rejects_an_unknown_diagnostic_key" {
  command = plan

  variables {
    diagnostic_log_categories = { firewall = ["AzureFirewallRule"] }
  }

  expect_failures = [var.diagnostic_log_categories]
}

run "rejects_a_mid_month_budget_start" {
  command = plan

  variables {
    budget_start_date = "2026-12-15"
  }

  expect_failures = [var.budget_start_date]
}
