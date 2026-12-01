# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks-system"
    }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
  tenant_id       = "00000000-0000-0000-0000-000000000002"
  environment     = "dev"
  location        = "eastus"
  unique_suffix   = "acme"
  tags            = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
}

run "namespace_and_hubs_live_in_the_env_group" {
  command = plan

  assert {
    condition = (
      azurerm_eventhub_namespace.this.name == "evhns-aiplat-dev-eus-acme" &&
      azurerm_eventhub_namespace.this.resource_group_name == "rg-aiplat-dev-eus" &&
      toset(keys(azurerm_eventhub.this)) == toset(["mcp_exchanges", "llm_requests"]) &&
      azurerm_eventhub.this["mcp_exchanges"].name == "mcp-exchanges"
    )
    error_message = "One namespace per environment with the two audit hubs."
  }
}

run "event_hubs_is_entra_only_and_private" {
  command = plan

  assert {
    condition = (
      !azurerm_eventhub_namespace.this.local_authentication_enabled &&
      azurerm_eventhub_namespace.this.minimum_tls_version == "1.2" &&
      !azurerm_eventhub_namespace.this.public_network_access_enabled
    )
    error_message = "No SAS keys, TLS 1.2, no public access."
  }

  assert {
    condition     = azurerm_eventhub_namespace.this.identity[0].type == "SystemAssigned"
    error_message = "The namespace has an identity for Capture."
  }
}

run "evidence_storage_is_entra_only_and_closed" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.evidence.name == "staiplatdevevacme" &&
      !azurerm_storage_account.evidence.shared_access_key_enabled &&
      !azurerm_storage_account.evidence.allow_nested_items_to_be_public &&
      azurerm_storage_account.evidence.min_tls_version == "TLS1_2"
    )
    error_message = "Evidence storage accepts Entra authentication only."
  }

  assert {
    condition = (
      azurerm_storage_account.evidence.network_rules[0].default_action == "Deny" &&
      length(azurerm_storage_account.evidence.network_rules[0].ip_rules) == 0 &&
      toset(azurerm_storage_account.evidence.network_rules[0].bypass) == toset(["AzureServices"])
    )
    error_message = "No IP is allowed; only trusted services such as Capture pass the firewall."
  }

  assert {
    condition     = azurerm_storage_container.outbox.name == "outbox" && azurerm_storage_container.evidence.name == "evidence"
    error_message = "Both containers exist."
  }
}

run "defaults_are_production_grade" {
  command = plan

  assert {
    condition = (
      azurerm_eventhub_namespace.this.sku == "Standard" &&
      azurerm_eventhub.this["llm_requests"].message_retention == 7 &&
      azurerm_storage_account.evidence.account_replication_type == "ZRS"
    )
    error_message = "Defaults: 7-day retention, zone-redundant evidence."
  }
}

run "dev_values_are_cheapest" {
  command = plan

  variables {
    event_hub_retention_days = 1
    evidence_replication     = "LRS"
  }

  assert {
    condition = (
      azurerm_eventhub_namespace.this.capacity == 1 &&
      azurerm_eventhub.this["mcp_exchanges"].message_retention == 1 &&
      azurerm_storage_account.evidence.account_replication_type == "LRS"
    )
    error_message = "DEV values are applied."
  }
}

run "rejects_basic_event_hubs" {
  command = plan

  variables {
    event_hubs_sku = "Basic"
  }

  expect_failures = [var.event_hubs_sku]
}

run "rejects_retention_over_7_days" {
  command = plan

  variables {
    event_hub_retention_days = 30
  }

  expect_failures = [var.event_hub_retention_days]
}

run "without_subnets_event_hubs_has_no_public_access" {
  command = plan

  assert {
    condition     = !azurerm_eventhub_namespace.this.public_network_access_enabled
    error_message = "No subnets, no public access."
  }
}

run "listed_subnets_reach_event_hubs_and_storage" {
  command = plan

  variables {
    event_hubs_allowed_subnets = ["aks_system", "apim"]
    evidence_allowed_subnets   = ["aks_system"]
  }

  assert {
    condition = (
      azurerm_eventhub_namespace.this.public_network_access_enabled &&
      azurerm_eventhub_namespace.this.network_rulesets[0].default_action == "Deny" &&
      # The mock gives every subnet the same ID, so the rule set holds one entry.
      [for r in azurerm_eventhub_namespace.this.network_rulesets[0].virtual_network_rule : r.subnet_id] == ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks-system"] &&
      length(azurerm_eventhub_namespace.this.network_rulesets[0].ip_rule) == 0
    )
    error_message = "Event Hubs admits the listed subnets only."
  }

  assert {
    condition = (
      toset(azurerm_storage_account.evidence.network_rules[0].virtual_network_subnet_ids) == toset(["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks-system"]) &&
      length(azurerm_storage_account.evidence.network_rules[0].ip_rules) == 0
    )
    error_message = "Evidence storage admits the listed subnets and no IP."
  }
}

run "capture_writes_with_the_namespace_identity" {
  command = plan

  assert {
    condition = (
      azurerm_eventhub.this["mcp_exchanges"].capture_description[0].enabled &&
      azurerm_eventhub.this["mcp_exchanges"].capture_description[0].destination[0].blob_container_name == "evidence" &&
      azurerm_eventhub.this["mcp_exchanges"].capture_description[0].destination[0].storage_authentication_type == "SystemAssigned" &&
      azurerm_role_assignment.capture_writer.role_definition_name == "Storage Blob Data Contributor"
    )
    error_message = "Capture is on by default and writes to evidence with the namespace identity."
  }
}

run "dev_turns_capture_off" {
  command = plan

  variables {
    capture_enabled = false
  }

  assert {
    condition     = length(azurerm_eventhub.this["llm_requests"].capture_description) == 0
    error_message = "No Capture when it is off."
  }
}
