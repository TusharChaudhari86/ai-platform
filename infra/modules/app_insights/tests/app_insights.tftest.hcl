# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  name                = "appi-test"
  resource_group_name = "rg-test"
  location            = "eastus"
  workspace_id        = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-shared/providers/Microsoft.OperationalInsights/workspaces/log-test"
}

run "stores_data_in_the_workspace_for_30_days" {
  command = plan

  assert {
    condition = (
      endswith(azurerm_application_insights.this.workspace_id, "/workspaces/log-test") &&
      azurerm_application_insights.this.retention_in_days == 30
    )
    error_message = "Workspace-based, 30-day retention by default."
  }
}

run "entra_only_and_private_by_default" {
  command = plan

  assert {
    condition = (
      !azurerm_application_insights.this.local_authentication_enabled &&
      azurerm_application_insights.this.ip_masking_enabled &&
      !azurerm_application_insights.this.internet_ingestion_enabled &&
      !azurerm_application_insights.this.internet_query_enabled
    )
    error_message = "No key-only ingestion; public endpoints off unless turned on."
  }
}

run "rejects_retention_app_insights_cannot_use" {
  command = plan

  variables {
    retention_days = 45
  }

  expect_failures = [var.retention_days]
}
