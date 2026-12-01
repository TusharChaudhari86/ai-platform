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

# Subnets from stage 2 with the matching service endpoint; looked up by name.
data "azurerm_subnet" "allowed" {
  for_each = toset(concat(var.event_hubs_allowed_subnets, var.evidence_allowed_subnets))

  name                 = local.names.subnets[each.key]
  virtual_network_name = local.names.vnet
  resource_group_name  = local.names.rg_env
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

  # Senders (APIM, mcp-gateway) arrive from the listed subnets through their
  # service endpoints. With no subnets, public access is off and there is no
  # rule set: azurerm refuses "Deny" without an IP or subnet rule.
  public_network_access_enabled = length(var.event_hubs_allowed_subnets) > 0

  dynamic "network_rulesets" {
    for_each = length(var.event_hubs_allowed_subnets) > 0 ? [1] : []

    content {
      default_action                 = "Deny"
      public_network_access_enabled  = true
      trusted_service_access_enabled = true
      ip_rule                        = []

      virtual_network_rule = [for k in var.event_hubs_allowed_subnets : {
        subnet_id                                       = data.azurerm_subnet.allowed[k].id
        ignore_missing_virtual_network_service_endpoint = false
      }]
    }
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

  # Every event copied into evidence storage, one folder per hub, written with
  # the namespace's own identity (no storage keys).
  dynamic "capture_description" {
    for_each = var.capture_enabled ? [1] : []

    content {
      enabled             = true
      encoding            = "Avro"
      interval_in_seconds = 300
      size_limit_in_bytes = 314572800
      skip_empty_archives = true

      destination {
        name                        = "EventHubArchive.AzureBlockBlob"
        archive_name_format         = "{Namespace}/{EventHub}/{PartitionId}/{Year}/{Month}/{Day}/{Hour}/{Minute}/{Second}"
        blob_container_name         = azurerm_storage_container.evidence.name
        storage_account_id          = azurerm_storage_account.evidence.id
        storage_authentication_type = "SystemAssigned"
      }
    }
  }

  depends_on = [azurerm_role_assignment.capture_writer]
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

  # No IP is allowed. "Enabled" so trusted Azure services (Event Hubs Capture)
  # and the listed subnets can pass the firewall.
  public_network_access = "Enabled"

  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices"]
    ip_rules                   = []
    virtual_network_subnet_ids = [for k in var.evidence_allowed_subnets : data.azurerm_subnet.allowed[k].id]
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

# The namespace's identity writes Capture files into the evidence container.
# Free; created even while Capture is off so turning it on needs no other change.
resource "azurerm_role_assignment" "capture_writer" {
  scope                = azurerm_storage_container.evidence.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_eventhub_namespace.this.identity[0].principal_id
}
