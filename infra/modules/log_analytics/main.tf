resource "azurerm_log_analytics_workspace" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = "PerGB2018"
  retention_in_days   = var.retention_days
  daily_quota_gb      = coalesce(var.daily_quota_gb, -1)
  tags                = var.tags

  # Entra only: no workspace keys for agents or the query API.
  local_authentication_enabled = false

  # Access by resource: a team can read logs of resources it has rights on,
  # without rights on the whole workspace.
  allow_resource_only_permissions = true

  internet_ingestion_access_type = var.public_ingestion_enabled ? "Enabled" : "Disabled"
  internet_query_access_type     = var.public_query_enabled ? "Enabled" : "Disabled"
}
