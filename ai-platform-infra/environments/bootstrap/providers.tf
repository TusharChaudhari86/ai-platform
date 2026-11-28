provider "azurerm" {
  subscription_id     = var.subscription_id
  tenant_id           = var.tenant_id
  storage_use_azuread = true

  # azurerm 5.x registers nothing by default. Registration is a landing-zone task.
  resource_provider_registrations = "none"

  features {}
}

provider "azuread" {
  tenant_id = var.tenant_id
}
