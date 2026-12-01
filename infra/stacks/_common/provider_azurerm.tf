# Linked into each stack that manages Azure resources: edit it here only.
provider "azurerm" {
  subscription_id = var.subscription_id
  tenant_id       = var.tenant_id

  # Shared keys are off on every storage account; use Entra for data-plane calls.
  storage_use_azuread = true

  # Register resource providers once with az (see README) rather than giving
  # Terraform subscription-wide rights.
  resource_provider_registrations = "none"

  features {
    resource_group {
      # Refuse to delete a group that still holds resources Terraform does not manage.
      prevent_deletion_if_contains_resources = true
    }

    # Soft delete, stated explicitly: a destroy frees the name, and a create
    # never silently recovers an old instance with stale settings.
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = false
    }

    cognitive_account {
      purge_soft_delete_on_destroy = true
    }

    api_management {
      purge_soft_delete_on_destroy = true
      recover_soft_deleted         = false
    }

    log_analytics_workspace {
      permanently_delete_on_destroy = true
    }
  }
}
