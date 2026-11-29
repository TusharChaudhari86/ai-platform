# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_log_analytics_workspace.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-nonprod-shared-eus/providers/Microsoft.OperationalInsights/workspaces/log-aiplat-nonprod-eus"
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
  tenant_id       = "00000000-0000-0000-0000-000000000002"
  environment     = "dev"
  location        = "eastus"
  unique_suffix   = "acme"
  tags            = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
}

run "workspace_is_shared_by_the_zone" {
  command = plan

  assert {
    condition = (
      azurerm_log_analytics_workspace.this.name == "log-aiplat-nonprod-eus" &&
      azurerm_log_analytics_workspace.this.resource_group_name == "rg-aiplat-nonprod-shared-eus" &&
      azurerm_log_analytics_workspace.this.tags["env"] == "nonprod"
    )
    error_message = "One workspace per zone, in the shared group (plan D16)."
  }
}

run "app_insights_is_per_environment_and_writes_to_the_workspace" {
  command = plan

  assert {
    condition = (
      azurerm_application_insights.this.name == "appi-aiplat-dev-eus" &&
      azurerm_application_insights.this.resource_group_name == "rg-aiplat-dev-eus" &&
      azurerm_application_insights.this.workspace_id == azurerm_log_analytics_workspace.this.id
    )
    error_message = "App Insights lives in the DEV group and stores data in the shared workspace."
  }
}

run "entra_only_and_private_by_default" {
  command = plan

  assert {
    condition = (
      !azurerm_log_analytics_workspace.this.local_authentication_enabled &&
      !azurerm_application_insights.this.local_authentication_enabled
    )
    error_message = "No workspace keys or key-only ingestion."
  }

  assert {
    condition = (
      azurerm_log_analytics_workspace.this.internet_ingestion_access_type == "Disabled" &&
      azurerm_log_analytics_workspace.this.internet_query_access_type == "Disabled" &&
      !azurerm_application_insights.this.internet_ingestion_enabled &&
      !azurerm_application_insights.this.internet_query_enabled
    )
    error_message = "Public ingestion and query are off unless a tfvars file turns them on."
  }

  assert {
    condition = (
      azurerm_log_analytics_workspace.this.daily_quota_gb == -1 &&
      azurerm_log_analytics_workspace.this.retention_in_days == 30 &&
      azurerm_application_insights.this.retention_in_days == 30
    )
    error_message = "Defaults: no cap, 30-day retention for both the workspace and App Insights."
  }
}

run "dev_values_open_public_endpoints_and_cap_ingestion" {
  command = plan

  variables {
    log_daily_quota_gb       = 0.1
    public_ingestion_enabled = true
    public_query_enabled     = true
  }

  assert {
    condition = (
      azurerm_log_analytics_workspace.this.daily_quota_gb == 0.1 &&
      azurerm_log_analytics_workspace.this.internet_query_access_type == "Enabled" &&
      azurerm_application_insights.this.internet_ingestion_enabled
    )
    error_message = "DEV values are applied."
  }
}

run "rejects_retention_under_30_days" {
  command = plan

  variables {
    log_retention_days = 7
  }

  expect_failures = [var.log_retention_days]
}

run "rejects_a_zero_quota" {
  command = plan

  variables {
    log_daily_quota_gb = 0
  }

  expect_failures = [var.log_daily_quota_gb]
}

run "rejects_retention_app_insights_cannot_use" {
  command = plan

  variables {
    log_retention_days = 45
  }

  expect_failures = [var.log_retention_days]
}
