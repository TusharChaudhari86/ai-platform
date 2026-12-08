# Where audit events go (plan D7): Event Hubs for the stream, a storage account
# for the outbox and long-term evidence.

# --- Event Hubs --------------------------------------------------------------------

resource "azurerm_eventhub_namespace" "this" {
  name                = var.namespace_name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = var.event_hubs_sku
  capacity            = var.event_hubs_capacity
  tags                = var.tags

  # Entra only: no SAS keys or connection strings.
  local_authentication_enabled = false
  minimum_tls_version          = "1.2"

  # Senders arrive from the listed subnets through their service endpoints;
  # operators from the listed IPs. With neither, public access is off and there
  # is no rule set: azurerm refuses "Deny" without an IP or subnet rule.
  public_network_access_enabled = length(var.event_hubs_allowed_subnet_ids) + length(var.event_hubs_allowed_ips) > 0

  dynamic "network_rulesets" {
    for_each = length(var.event_hubs_allowed_subnet_ids) + length(var.event_hubs_allowed_ips) > 0 ? [1] : []

    content {
      default_action                 = "Deny"
      public_network_access_enabled  = true
      trusted_service_access_enabled = true
      ip_rule                        = [for ip in var.event_hubs_allowed_ips : { ip_mask = ip, action = "Allow" }]

      virtual_network_rule = [for subnet_id in var.event_hubs_allowed_subnet_ids : {
        subnet_id                                       = subnet_id
        ignore_missing_virtual_network_service_endpoint = false
      }]
    }
  }

  # Capture writes to evidence storage with this identity.
  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_eventhub" "this" {
  for_each = var.event_hubs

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

# --- Evidence storage --------------------------------------------------------------

resource "azurerm_storage_account" "evidence" {
  name                     = var.storage_account_name
  resource_group_name      = var.resource_group_name
  location                 = var.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = var.evidence_replication
  tags                     = var.tags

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
    virtual_network_subnet_ids = var.evidence_allowed_subnet_ids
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

# Events a sender could not deliver yet, replayed in write order.
resource "azurerm_storage_container" "outbox" {
  name                  = var.outbox_container_name
  storage_account_id    = azurerm_storage_account.evidence.id
  container_access_type = "private"
}

# Event Hubs Capture target.
resource "azurerm_storage_container" "evidence" {
  name                  = var.evidence_container_name
  storage_account_id    = azurerm_storage_account.evidence.id
  container_access_type = "private"
}

# Evidence cannot be changed or deleted for the retention period.
resource "azurerm_storage_container_immutability_policy" "evidence" {
  storage_container_resource_manager_id = azurerm_storage_container.evidence.id
  immutability_period_in_days           = var.evidence_retention_days
  locked                                = var.evidence_policy_locked
}

# Consumers with their own position in every hub, so they never compete with
# the operators' reader on $Default (logging plan L3).
resource "azurerm_eventhub_consumer_group" "this" {
  for_each = { for pair in setproduct(keys(var.event_hubs), var.consumer_groups) : "${pair[0]}/${pair[1]}" => { hub = pair[0], group = pair[1] } }

  name                = each.value.group
  namespace_name      = azurerm_eventhub_namespace.this.name
  eventhub_name       = azurerm_eventhub.this[each.value.hub].name
  resource_group_name = var.resource_group_name
}

# More private containers in the evidence account, for example the log
# consumer's checkpoints and rejected events. Not immutable.
resource "azurerm_storage_container" "extra" {
  for_each = var.extra_container_names

  name                  = each.value
  storage_account_id    = azurerm_storage_account.evidence.id
  container_access_type = "private"
}

# Evidence is deleted once its immutability period is over, when asked to.
# Immutability blocks deletion before that; this only cleans up after it.
resource "azurerm_storage_management_policy" "evidence" {
  count = var.evidence_delete_after_days == null ? 0 : 1

  storage_account_id = azurerm_storage_account.evidence.id

  rule {
    name    = "delete-evidence-after-retention"
    enabled = true

    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["${azurerm_storage_container.evidence.name}/"]
    }

    actions {
      base_blob {
        delete_after_days_since_creation_greater_than = var.evidence_delete_after_days
      }
    }
  }
}

# Operators who may read the audit stream (read only).
resource "azurerm_role_assignment" "reader" {
  for_each = toset(var.event_hubs_reader_principal_ids)

  scope                = azurerm_eventhub_namespace.this.id
  role_definition_name = "Azure Event Hubs Data Receiver"
  principal_id         = each.value
}

# Who may send to one hub, by hub key: for example operators sending access
# change events (logging plan L7).
resource "azurerm_role_assignment" "sender" {
  for_each = { for pair in flatten([for hub, ids in var.event_hub_sender_principal_ids : [for id in ids : { hub = hub, id = id }]]) : "${pair.hub}/${pair.id}" => pair }

  scope                = azurerm_eventhub.this[each.value.hub].id
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = each.value.id
}

# The namespace's identity writes Capture files into the evidence container.
# Free; created even while Capture is off so turning it on needs no other change.
resource "azurerm_role_assignment" "capture_writer" {
  scope                = azurerm_storage_container.evidence.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_eventhub_namespace.this.identity[0].principal_id
}
