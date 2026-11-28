mock_provider "azurerm" {
  mock_data "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s" }
  }
  mock_data "azurerm_log_analytics_workspace" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/log" }
  }
  mock_resource "azurerm_storage_account" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/st" }
  }
  mock_resource "azurerm_eventhub_namespace" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.EventHub/namespaces/ns" }
  }
  mock_resource "azurerm_key_vault" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.KeyVault/vaults/kv" }
  }
  mock_resource "azurerm_cognitive_account" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.CognitiveServices/accounts/oai" }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id"
      principal_id = "00000000-0000-0000-0000-0000000000d1"
    }
  }
  mock_resource "azurerm_monitor_action_group" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Insights/actionGroups/ag" }
  }
}

variables {
  environment       = "dev"
  zone              = "nonprod"
  location          = "eastus"
  unique_suffix     = "acme"
  tenant_id         = "00000000-0000-0000-0000-00000000000a"
  apim_principal_id = "00000000-0000-0000-0000-0000000000c1"
  audit             = { processing_units = 1, evidence_retention_days = 30 }
  models = {
    deployments = { "gpt-chat" = { model_name = "gpt-4o", model_version = "2024-11-20", capacity = 50 } }
  }
  alert_emails = { platform = "platform-alerts@example.test" }
  tags         = { owner = "ai-platform" }
}

run "resources_land_in_the_env_core_group_with_landing_lookups" {
  command = plan

  assert {
    condition = (
      data.azurerm_subnet.private_endpoints.virtual_network_name == "vnet-aiplat-nonprod-spoke-eus" &&
      data.azurerm_subnet.private_endpoints.resource_group_name == "rg-aiplat-nonprod-landing-eus" &&
      length(azurerm_monitor_metric_alert.platform) == 4
    )
    error_message = "Core must find the landing spoke by name and create its alerts."
  }
}

run "services_named_for_gateway_lookups" {
  command = plan

  assert {
    condition = (
      module.models.deployment_names == tolist(["gpt-chat"]) &&
      output.eventhub_namespace_fqdn == "evhns-aiplat-dev-eus-acme.servicebus.windows.net"
    )
    error_message = "Models and audit must be named by convention so the gateway stack can find them."
  }
}
