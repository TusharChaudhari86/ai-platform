# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  name                = "log-test"
  resource_group_name = "rg-test"
  location            = "eastus"
}

run "entra_only_and_private_by_default" {
  command = plan

  assert {
    condition = (
      !azurerm_log_analytics_workspace.this.local_authentication_enabled &&
      azurerm_log_analytics_workspace.this.allow_resource_only_permissions &&
      azurerm_log_analytics_workspace.this.internet_ingestion_access_type == "Disabled" &&
      azurerm_log_analytics_workspace.this.internet_query_access_type == "Disabled"
    )
    error_message = "No workspace keys; public ingestion and query off unless turned on."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.this.daily_quota_gb == -1 && azurerm_log_analytics_workspace.this.retention_in_days == 30
    error_message = "Defaults: no cap, 30-day retention."
  }
}

run "cap_and_public_endpoints_follow_inputs" {
  command = plan

  variables {
    daily_quota_gb           = 0.1
    public_ingestion_enabled = true
    public_query_enabled     = true
  }

  assert {
    condition = (
      azurerm_log_analytics_workspace.this.daily_quota_gb == 0.1 &&
      azurerm_log_analytics_workspace.this.internet_ingestion_access_type == "Enabled" &&
      azurerm_log_analytics_workspace.this.internet_query_access_type == "Enabled"
    )
    error_message = "Cap and public access follow the inputs."
  }
}

run "rejects_retention_under_30_days" {
  command = plan

  variables {
    retention_days = 7
  }

  expect_failures = [var.retention_days]
}

run "rejects_a_zero_quota" {
  command = plan

  variables {
    daily_quota_gb = 0
  }

  expect_failures = [var.daily_quota_gb]
}
