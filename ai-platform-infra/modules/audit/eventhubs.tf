locals {
  hubs = {
    (var.names.hub_mcp)         = var.hubs.mcp_partitions
    (var.names.hub_llm)         = var.hubs.llm_partitions
    (var.names.hub_first_party) = var.hubs.first_party_partitions
  }

  hub_consumer_groups = merge({}, [
    for hub in keys(local.hubs) : { for group in var.consumer_groups : "${hub}|${group}" => { hub = hub, group = group } }
  ]...)
}

resource "azurerm_user_assigned_identity" "capture" {
  name                = var.names.capture_identity
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_eventhub_namespace" "audit" {
  name                          = var.names.eventhub_namespace
  location                      = var.location
  resource_group_name           = var.resource_group_name
  sku                           = "Premium"
  capacity                      = var.processing_units
  local_authentication_enabled  = false
  public_network_access_enabled = false
  minimum_tls_version           = "1.2"
  tags                          = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.capture.id]
  }
}

resource "azurerm_eventhub" "this" {
  for_each = local.hubs

  name              = each.key
  namespace_id      = azurerm_eventhub_namespace.audit.id
  partition_count   = each.value
  message_retention = var.hubs.retention_days

  capture_description {
    enabled             = true
    encoding            = "Avro"
    interval_in_seconds = 300
    size_limit_in_bytes = 314572800
    skip_empty_archives = true

    destination {
      name                        = "EventHubArchive.AzureBlockBlob"
      archive_name_format         = "{Namespace}/{EventHub}/{PartitionId}/{Year}/{Month}/{Day}/{Hour}/{Minute}/{Second}"
      blob_container_name         = azurerm_storage_container.this["evidence"].name
      storage_account_id          = azurerm_storage_account.audit.id
      storage_authentication_type = "UserAssigned"
      storage_authentication_id   = azurerm_user_assigned_identity.capture.id
    }
  }

  depends_on = [azurerm_role_assignment.capture_writer]
}

resource "azurerm_eventhub_consumer_group" "this" {
  for_each = local.hub_consumer_groups

  name                = each.value.group
  eventhub_name       = azurerm_eventhub.this[each.value.hub].name
  namespace_name      = azurerm_eventhub_namespace.audit.name
  resource_group_name = var.resource_group_name
}

resource "azurerm_role_assignment" "llm_audit_senders" {
  for_each = var.llm_audit_senders

  scope                = azurerm_eventhub.this[var.names.hub_llm].id
  role_definition_name = "Azure Event Hubs Data Sender"
  principal_id         = each.value
  principal_type       = "ServicePrincipal"
}

resource "azurerm_private_endpoint" "namespace" {
  name                = "pe-${var.names.eventhub_namespace}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-namespace"
    private_connection_resource_id = azurerm_eventhub_namespace.audit.id
    subresource_names              = ["namespace"]
    is_manual_connection           = false
  }

  dynamic "private_dns_zone_group" {
    for_each = var.private_endpoint.eventhub_dns_zone_id == null ? [] : [var.private_endpoint.eventhub_dns_zone_id]

    content {
      name                 = "central"
      private_dns_zone_ids = [private_dns_zone_group.value]
    }
  }
}
