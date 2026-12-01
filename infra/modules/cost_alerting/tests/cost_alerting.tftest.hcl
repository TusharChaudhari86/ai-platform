# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_monitor_action_group.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-shared/providers/Microsoft.Insights/actionGroups/ag-test"
  }
}

variables {
  action_group_name       = "ag-test"
  action_group_short_name = "aiplat-np"
  resource_group_name     = "rg-shared"
  alert_email             = "owner@contoso.com"
  budget_name             = "budget-test"
  subscription_id         = "00000000-0000-0000-0000-000000000001"
  monthly_budget          = 150
  budget_start_date       = "2026-12-01"
}

run "budget_warns_at_80_and_100_percent" {
  command = plan

  assert {
    condition = (
      azurerm_consumption_budget_subscription.this.amount == 150 &&
      azurerm_consumption_budget_subscription.this.subscription_id == "/subscriptions/00000000-0000-0000-0000-000000000001" &&
      toset([for n in azurerm_consumption_budget_subscription.this.notification : "${n.threshold_type}-${n.threshold}"]) == toset(["Actual-80", "Actual-100", "Forecasted-100"]) &&
      azurerm_monitor_action_group.this.email_receiver[0].email_address == "owner@contoso.com"
    )
    error_message = "Budget warns at 80% and 100% actual and 100% forecast, to the alert mailbox."
  }
}

run "rejects_a_mid_month_budget_start" {
  command = plan

  variables {
    budget_start_date = "2026-12-15"
  }

  expect_failures = [var.budget_start_date]
}

run "rejects_a_bad_email" {
  command = plan

  variables {
    alert_email = "nobody"
  }

  expect_failures = [var.alert_email]
}
