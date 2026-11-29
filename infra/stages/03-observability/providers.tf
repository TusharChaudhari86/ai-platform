provider "azurerm" {
  subscription_id = var.subscription_id
  tenant_id       = var.tenant_id

  # Shared keys are off on every storage account; use Entra for data-plane calls.
  storage_use_azuread = true

  # azurerm 5.x registers nothing by default. Register providers once with az
  # (see README) rather than giving Terraform subscription-wide rights.
  resource_provider_registrations = "none"

  features {
    resource_group {
      # Refuse to delete a group that still holds resources Terraform does not manage.
      prevent_deletion_if_contains_resources = true
    }
  }
}
