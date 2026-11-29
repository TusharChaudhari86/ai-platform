module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  tags  = merge(var.tags, { env = var.environment })
}

# Created by stage 1; looked up by name (plan D17).
data "azurerm_resource_group" "env" {
  name = local.names.rg_env
}

# --- Event Hubs: the audit stream (plan D7) -------------------------------------

resource "azurerm_eventhub_namespace" "this" {
  name                = local.names.event_hubs_namespace
  resource_group_name = data.azurerm_resource_group.env.name
  location            = var.location
  sku                 = var.event_hubs_sku
  capacity            = var.event_hubs_capacity
  tags                = local.tags

  # Entra only: no SAS keys or connection strings.
  local_authentication_enabled = false
  minimum_tls_version          = "1.2"

  # Senders (APIM, mcp-gateway) arrive through the private endpoint in stage 10.
  public_network_access_enabled = false

  network_rulesets {
    default_action                 = "Deny"
    public_network_access_enabled  = false
    trusted_service_access_enabled = true
  }

  # Capture (stage 12) writes to evidence storage with this identity.
  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_eventhub" "this" {
  for_each = local.names.event_hubs

  name              = each.value
  namespace_id      = azurerm_eventhub_namespace.this.id
  partition_count   = 2
  message_retention = var.event_hub_retention_days
}

# --- Evidence storage -----------------------------------------------------------

resource "azurerm_storage_account" "evidence" {
  name                     = local.names.evidence_storage
  resource_group_name      = data.azurerm_resource_group.env.name
  location                 = var.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = var.evidence_replication
  tags                     = local.tags

  # Entra only: no account keys, no SAS, no anonymous access.
  shared_access_key_enabled         = false
  default_to_oauth_authentication   = true
  local_user_enabled                = false
  allow_nested_items_to_be_public   = false
  cross_tenant_replication_enabled  = false
  min_tls_version                   = "TLS1_2"
  https_traffic_only_enabled        = true
  infrastructure_encryption_enabled = true

  # No IP is allowed. "Enabled" only so trusted Azure services, here Event Hubs
  # Capture, can pass the firewall; everything else uses the private endpoint.
  public_network_access = "Enabled"

  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
    ip_rules       = []
  }

  blob_properties {
    delete_retention_policy {
      days = 7
    }

    container_delete_retention_policy {
      days = 7
    }
  }
}

# Events mcp-gateway could not send yet, replayed in write order.
resource "azurerm_storage_container" "outbox" {
  name                  = local.names.outbox_container
  storage_account_id    = azurerm_storage_account.evidence.id
  container_access_type = "private"
}

# Event Hubs Capture target; made immutable in stage 12.
resource "azurerm_storage_container" "evidence" {
  name                  = local.names.evidence_container
  storage_account_id    = azurerm_storage_account.evidence.id
  container_access_type = "private"
}
