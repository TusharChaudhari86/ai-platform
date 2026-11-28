resource "azurerm_storage_account" "audit" {
  name                     = var.names.audit_storage
  location                 = var.location
  resource_group_name      = var.resource_group_name
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "GZRS"
  access_tier              = "Hot"

  https_traffic_only_enabled        = true
  min_tls_version                   = "TLS1_2"
  shared_access_key_enabled         = false
  default_to_oauth_authentication   = true
  public_network_access             = var.storage_network_mode == "private_only" ? "Disabled" : "Enabled"
  allow_nested_items_to_be_public   = false
  cross_tenant_replication_enabled  = false
  infrastructure_encryption_enabled = true
  local_user_enabled                = false
  sftp_enabled                      = false
  allowed_copy_scope                = "PrivateLink"

  network_rules {
    default_action = "Deny"
    bypass         = ["None"]

    dynamic "private_link_access" {
      for_each = var.storage_network_mode == "trusted_instance" ? [azurerm_eventhub_namespace.audit.id] : []

      content {
        endpoint_resource_id = private_link_access.value
      }
    }
  }

  blob_properties {
    versioning_enabled = false

    delete_retention_policy {
      days = 30
    }

    container_delete_retention_policy {
      days = 30
    }
  }

  # The public endpoint, when on, admits only the Event Hubs namespace above.
  tags = merge(var.tags, var.storage_network_mode == "trusted_instance" ? { public-access-exception = "G4-event-hubs-capture" } : {})
}

resource "azurerm_storage_container" "this" {
  for_each = {
    outbox   = var.names.container_outbox
    evidence = var.names.container_evidence
  }

  name                  = each.value
  storage_account_id    = azurerm_storage_account.audit.id
  container_access_type = "private"
}

resource "azurerm_storage_container_immutability_policy" "evidence" {
  storage_container_resource_manager_id = azurerm_storage_container.this["evidence"].id
  immutability_period_in_days           = var.evidence.retention_days
  locked                                = var.evidence.locked
  protected_append_writes_enabled       = false
}

resource "azurerm_storage_management_policy" "audit" {
  storage_account_id = azurerm_storage_account.audit.id

  rule {
    name    = "evidence-tiering"
    enabled = true

    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["${var.names.container_evidence}/"]
    }

    actions {
      base_blob {
        tier_to_cool_after_days_since_creation_greater_than    = var.evidence.cool_after_days
        tier_to_archive_after_days_since_creation_greater_than = var.evidence.archive_after_days
      }
    }
  }

  rule {
    name    = "outbox-expiry"
    enabled = true

    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["${var.names.container_outbox}/"]
    }

    actions {
      base_blob {
        delete_after_days_since_creation_greater_than = var.outbox_delete_after_days
      }
    }
  }
}

resource "azurerm_role_assignment" "capture_writer" {
  scope                = azurerm_storage_container.this["evidence"].id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.capture.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_private_endpoint" "blob" {
  name                = "pe-${var.names.audit_storage}-blob"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-blob"
    private_connection_resource_id = azurerm_storage_account.audit.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  dynamic "private_dns_zone_group" {
    for_each = var.private_endpoint.blob_dns_zone_id == null ? [] : [var.private_endpoint.blob_dns_zone_id]

    content {
      name                 = "central"
      private_dns_zone_ids = [private_dns_zone_group.value]
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "namespace" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "to-log-analytics"
  target_resource_id         = azurerm_eventhub_namespace.audit.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}

resource "azurerm_monitor_diagnostic_setting" "blob" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "to-log-analytics"
  target_resource_id         = "${azurerm_storage_account.audit.id}/blobServices/default"
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "audit"
  }

  enabled_metric {
    category = "Transaction"
  }
}
