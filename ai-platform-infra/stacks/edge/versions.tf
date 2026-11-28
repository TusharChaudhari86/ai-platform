terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source                = "hashicorp/azurerm"
      version               = "~> 5.15"
      configuration_aliases = [azurerm.apim]
    }
  }
}
