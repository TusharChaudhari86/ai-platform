resource "azurerm_storage_account" "state" {
  name                     = local.state_account_name
  resource_group_name      = azurerm_resource_group.this["ops-${var.primary_region}"].name
  location                 = var.primary_region
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = var.state.replication_type
  access_tier              = "Hot"

  https_traffic_only_enabled        = true
  min_tls_version                   = "TLS1_2"
  shared_access_key_enabled         = false
  default_to_oauth_authentication   = true
  public_network_access             = "Disabled"
  allow_nested_items_to_be_public   = false
  cross_tenant_replication_enabled  = false
  infrastructure_encryption_enabled = true
  local_user_enabled                = false
  sftp_enabled                      = false
  allowed_copy_scope                = "PrivateLink"

  blob_properties {
    versioning_enabled  = true
    change_feed_enabled = true

    delete_retention_policy {
      days = var.state.retention_days
    }

    container_delete_retention_policy {
      days = var.state.retention_days
    }
  }

  network_rules {
    default_action = "Deny"
    bypass         = ["None"]
  }

  tags = merge(var.tags, { purpose = "terraform-state" })

  lifecycle {
    precondition {
      condition     = length(local.state_account_name) <= 24
      error_message = "State account name ${local.state_account_name} exceeds 24 characters; shorten name_prefix or state_account_suffix."
    }
  }
}

resource "azurerm_storage_container" "state" {
  for_each = local.containers

  name                  = each.key
  storage_account_id    = azurerm_storage_account.state.id
  container_access_type = "private"
}

# Lock only the state account. A resource group lock would stop Jenkins from
# deleting agent instances when it scales a pool in.
resource "azurerm_management_lock" "state" {
  count = var.enable_delete_locks ? 1 : 0

  name       = "lock-terraform-state"
  scope      = azurerm_storage_account.state.id
  lock_level = "CanNotDelete"
  notes      = "Terraform state for the ${local.zone} zone. Removal needs a change record."
}

resource "azurerm_monitor_diagnostic_setting" "state_blob" {
  count = var.log_analytics_workspace_id == null ? 0 : 1

  name                       = "state-access-to-log-analytics"
  target_resource_id         = "${azurerm_storage_account.state.id}/blobServices/default"
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }

  enabled_metric {
    category = "Transaction"
  }
}
