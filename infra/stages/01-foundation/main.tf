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

data "azurerm_client_config" "current" {}

# --- Resource groups (plan D16) -----------------------------------------------

resource "azurerm_resource_group" "env" {
  name     = local.names.rg_env
  location = var.location
  tags     = local.tags
}

# Shared by the zone's environments. Its env tag is the zone, not one environment.
resource "azurerm_resource_group" "shared" {
  name     = local.names.rg_shared
  location = var.location
  tags     = merge(var.tags, { env = module.names.zone })
}

# --- Terraform state ------------------------------------------------------------

resource "azurerm_storage_account" "state" {
  name                     = local.names.state_storage
  resource_group_name      = azurerm_resource_group.shared.name
  location                 = var.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "ZRS"
  tags                     = azurerm_resource_group.shared.tags

  # Entra only: no account keys, no SAS, no anonymous access.
  shared_access_key_enabled         = false
  default_to_oauth_authentication   = true
  local_user_enabled                = false
  allow_nested_items_to_be_public   = false
  cross_tenant_replication_enabled  = false
  min_tls_version                   = "TLS1_2"
  https_traffic_only_enabled        = true
  infrastructure_encryption_enabled = true

  # Reachable only from the listed laptop IPs until a private agent exists.
  public_network_access = "Enabled"

  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
    ip_rules       = var.state_allowed_ips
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
  }
}

resource "azurerm_storage_container" "state" {
  name                  = local.names.state_container
  storage_account_id    = azurerm_storage_account.state.id
  container_access_type = "private"
}

# Whoever applies this stage can read and write state; nobody else yet.
resource "azurerm_role_assignment" "state_writer" {
  scope                = azurerm_storage_container.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}
