resource "azurerm_application_insights" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  application_type    = "web"
  workspace_id        = var.workspace_id
  retention_in_days   = var.retention_days # Azure default is 90
  tags                = var.tags

  # Services send telemetry with their managed identity, not with the
  # instrumentation key alone.
  local_authentication_enabled = false
  ip_masking_enabled           = true

  internet_ingestion_enabled = var.public_ingestion_enabled
  internet_query_enabled     = var.public_query_enabled
}
