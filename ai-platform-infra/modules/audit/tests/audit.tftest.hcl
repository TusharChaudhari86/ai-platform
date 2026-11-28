mock_provider "azurerm" {
  mock_resource "azurerm_storage_account" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/staiplatdevaeusacme" }
  }
  mock_resource "azurerm_eventhub_namespace" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.EventHub/namespaces/evhns" }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-capture"
      principal_id = "00000000-0000-0000-0000-0000000000d1"
    }
  }
}

variables {
  names = {
    eventhub_namespace = "evhns-aiplat-dev-eus-acme"
    audit_storage      = "staiplatdevaeusacme"
    capture_identity   = "id-aiplat-dev-capture-eus"
    hub_mcp            = "mcp-exchanges"
    hub_llm            = "llm-audit"
    hub_first_party    = "first-party"
    container_outbox   = "outbox"
    container_evidence = "evidence"
  }
  location            = "eastus"
  resource_group_name = "rg-aiplat-dev-core-eus"
  processing_units    = 1
  evidence            = { retention_days = 30 }
  llm_audit_senders   = { apim = "00000000-0000-0000-0000-0000000000c1" }
  private_endpoint    = { subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/s" }
  tags                = { owner = "ai-platform" }
}

run "namespace_is_premium_entra_only_and_private" {
  command = plan

  assert {
    condition = (
      azurerm_eventhub_namespace.audit.sku == "Premium" &&
      !azurerm_eventhub_namespace.audit.local_authentication_enabled &&
      !azurerm_eventhub_namespace.audit.public_network_access_enabled
    )
    error_message = "Namespace must be Premium, Entra-only and private."
  }
}

run "every_hub_captures_to_evidence_with_managed_identity" {
  command = plan

  assert {
    condition = alltrue([
      for hub in azurerm_eventhub.this :
      hub.capture_description[0].enabled &&
      hub.capture_description[0].destination[0].blob_container_name == "evidence" &&
      hub.capture_description[0].destination[0].storage_authentication_type == "UserAssigned"
    ]) && length(azurerm_eventhub.this) == 3
    error_message = "All three hubs must capture into the evidence container with the capture identity."
  }

  assert {
    condition     = length(azurerm_eventhub_consumer_group.this) == 9
    error_message = "Each hub gets the three consumer groups."
  }
}

run "evidence_is_immutable_and_unlocked_by_default" {
  command = plan

  assert {
    condition = (
      azurerm_storage_container_immutability_policy.evidence.immutability_period_in_days == 30 &&
      azurerm_storage_container_immutability_policy.evidence.locked == false &&
      !azurerm_storage_account.audit.shared_access_key_enabled &&
      azurerm_storage_account.audit.account_replication_type == "GZRS"
    )
    error_message = "Evidence must have a retention policy, unlocked unless set, on GZRS storage without shared keys."
  }
}

run "trusted_instance_mode_admits_only_the_namespace_and_is_tagged" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.audit.network_rules[0].default_action == "Deny" &&
      length(azurerm_storage_account.audit.network_rules[0].private_link_access) == 1 &&
      azurerm_storage_account.audit.tags["public-access-exception"] == "G4-event-hubs-capture"
    )
    error_message = "Public endpoint must deny all but the namespace and carry the exception tag."
  }
}

run "private_only_mode_disables_public_endpoint" {
  command = plan

  variables {
    storage_network_mode = "private_only"
  }

  assert {
    condition     = azurerm_storage_account.audit.public_network_access == "Disabled" && !contains(keys(azurerm_storage_account.audit.tags), "public-access-exception")
    error_message = "private_only must disable the public endpoint and drop the exception tag."
  }
}
