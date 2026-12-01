# Zone bootstrap: the shared resource group and the storage account that holds
# every stack's Terraform state for this zone. Applied first, with local state,
# then its own state is moved into the account it created.
module "naming" {
  source          = "../../../modules/naming"
  zone            = var.zone
  location        = var.location
  subscription_id = var.subscription_id
  unique_token    = var.unique_token
}

locals {
  names = module.naming.zone
  tags  = merge(var.tags, { env = var.zone })
}

resource "azurerm_resource_group" "shared" {
  name     = local.names.resource_group
  location = var.location
  tags     = local.tags
}

# Inline, not a module: prevent_destroy cannot be set from a variable, and the
# state account is the one resource that must never be destroyed by mistake.
resource "azurerm_storage_account" "state" {
  name                     = local.names.state_storage
  resource_group_name      = azurerm_resource_group.shared.name
  location                 = var.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "ZRS"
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

  # Reachable only from the operators' IPs until a private agent exists.
  public_network_access = "Enabled"

  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
    ip_rules       = var.operator_ips
  }

  # Recover an overwritten or deleted state file.
  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = 30
    }

    container_delete_retention_policy {
      days = 30
    }
  }

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = length(var.operator_ips) > 0
      error_message = "operator_ips must list at least one IP, or nobody can reach the state."
    }
  }
}

resource "azurerm_storage_container" "state" {
  name                  = local.names.state_container
  storage_account_id    = azurerm_storage_account.state.id
  container_access_type = "private"
}

# Operators can read and write state; nobody else.
resource "azurerm_role_assignment" "state_writer" {
  for_each = toset(var.operator_object_ids)

  scope                = azurerm_storage_container.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
}
