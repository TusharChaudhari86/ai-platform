# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = azurerm_storage_container.evidence
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Storage/storageAccounts/sttestev/blobServices/default/containers/evidence"
  }
}

variables {
  resource_group_name  = "rg-test"
  location             = "eastus"
  namespace_name       = "evhns-test"
  event_hubs           = { mcp_exchanges = "evh-mcp-exchanges", llm_requests = "evh-llm-requests" }
  storage_account_name = "sttestev"
}

run "namespace_and_hubs_follow_inputs" {
  command = plan

  assert {
    condition = (
      azurerm_eventhub_namespace.this.name == "evhns-test" &&
      toset(keys(azurerm_eventhub.this)) == toset(["mcp_exchanges", "llm_requests"]) &&
      azurerm_eventhub.this["mcp_exchanges"].name == "evh-mcp-exchanges"
    )
    error_message = "One namespace with the listed hubs."
  }
}

run "event_hubs_is_entra_only_and_private_by_default" {
  command = plan

  assert {
    condition = (
      !azurerm_eventhub_namespace.this.local_authentication_enabled &&
      azurerm_eventhub_namespace.this.minimum_tls_version == "1.2" &&
      !azurerm_eventhub_namespace.this.public_network_access_enabled &&
      azurerm_eventhub_namespace.this.identity[0].type == "SystemAssigned"
    )
    error_message = "No SAS keys, TLS 1.2, no public access without subnets, identity for Capture."
  }
}

run "listed_subnets_reach_event_hubs_and_storage" {
  command = plan

  variables {
    event_hubs_allowed_subnet_ids = ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-aks", "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-apim"]
    evidence_allowed_subnet_ids   = ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-aks"]
  }

  assert {
    condition = (
      azurerm_eventhub_namespace.this.public_network_access_enabled &&
      azurerm_eventhub_namespace.this.network_rulesets[0].default_action == "Deny" &&
      length(azurerm_eventhub_namespace.this.network_rulesets[0].virtual_network_rule) == 2 &&
      length(azurerm_eventhub_namespace.this.network_rulesets[0].ip_rule) == 0
    )
    error_message = "Event Hubs admits the listed subnets only."
  }

  assert {
    condition = (
      length(azurerm_storage_account.evidence.network_rules[0].virtual_network_subnet_ids) == 1 &&
      length(azurerm_storage_account.evidence.network_rules[0].ip_rules) == 0
    )
    error_message = "Evidence storage admits the listed subnets and no IP."
  }
}

run "listed_ips_and_readers_reach_event_hubs" {
  command = plan

  variables {
    event_hubs_allowed_ips          = ["203.0.113.10", "198.51.100.0/30"]
    event_hubs_reader_principal_ids = ["00000000-0000-0000-0000-0000000000aa"]
  }

  assert {
    condition = (
      azurerm_eventhub_namespace.this.public_network_access_enabled &&
      azurerm_eventhub_namespace.this.network_rulesets[0].default_action == "Deny" &&
      toset([for rule in azurerm_eventhub_namespace.this.network_rulesets[0].ip_rule : rule.ip_mask]) == toset(["203.0.113.10", "198.51.100.0/30"]) &&
      alltrue([for rule in azurerm_eventhub_namespace.this.network_rulesets[0].ip_rule : rule.action == "Allow"])
    )
    error_message = "Event Hubs admits the listed IPs."
  }

  assert {
    condition = (
      length(azurerm_role_assignment.reader) == 1 &&
      azurerm_role_assignment.reader["00000000-0000-0000-0000-0000000000aa"].role_definition_name == "Azure Event Hubs Data Receiver"
    )
    error_message = "Listed readers get Data Receiver, nothing more."
  }
}

run "no_readers_by_default" {
  command = plan

  assert {
    condition     = length(azurerm_role_assignment.reader) == 0
    error_message = "Nobody may read the audit stream unless listed."
  }
}

run "rejects_bad_ips" {
  command = plan

  variables {
    event_hubs_allowed_ips = ["not-an-ip"]
  }

  expect_failures = [var.event_hubs_allowed_ips]
}

run "evidence_storage_is_entra_only_and_closed" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.evidence.name == "sttestev" &&
      !azurerm_storage_account.evidence.shared_access_key_enabled &&
      !azurerm_storage_account.evidence.allow_nested_items_to_be_public &&
      azurerm_storage_account.evidence.min_tls_version == "TLS1_2" &&
      azurerm_storage_account.evidence.network_rules[0].default_action == "Deny" &&
      toset(azurerm_storage_account.evidence.network_rules[0].bypass) == toset(["AzureServices"])
    )
    error_message = "Evidence storage accepts Entra authentication only; only trusted services pass the firewall."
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
      azurerm_storage_account.evidence.account_replication_type == "ZRS" &&
      azurerm_storage_container_immutability_policy.evidence.immutability_period_in_days == 365 &&
      azurerm_storage_container_immutability_policy.evidence.locked
    )
    error_message = "Defaults: 7-day retention, zone-redundant evidence, locked for a year."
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

run "cheap_values_are_applied" {
  command = plan

  variables {
    event_hub_retention_days = 1
    evidence_replication     = "LRS"
    capture_enabled          = false
    evidence_retention_days  = 1
    evidence_policy_locked   = false
  }

  assert {
    condition = (
      azurerm_eventhub_namespace.this.capacity == 1 &&
      azurerm_eventhub.this["mcp_exchanges"].message_retention == 1 &&
      length(azurerm_eventhub.this["llm_requests"].capture_description) == 0 &&
      azurerm_storage_account.evidence.account_replication_type == "LRS" &&
      azurerm_storage_container_immutability_policy.evidence.immutability_period_in_days == 1 &&
      !azurerm_storage_container_immutability_policy.evidence.locked
    )
    error_message = "DEV-style values are applied."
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

run "log_consumer_containers_lifecycle_and_senders" {
  command = plan

  variables {
    consumer_groups                = ["log-ingest"]
    extra_container_names          = { checkpoints = "log-checkpoints", quarantine = "log-quarantine" }
    evidence_retention_days        = 1
    evidence_delete_after_days     = 1
    event_hub_sender_principal_ids = { llm_requests = ["00000000-0000-0000-0000-0000000000a1"] }
  }

  assert {
    condition = (
      toset(keys(azurerm_eventhub_consumer_group.this)) == toset(["mcp_exchanges/log-ingest", "llm_requests/log-ingest"]) &&
      azurerm_storage_container.extra["checkpoints"].name == "log-checkpoints" &&
      azurerm_storage_container.extra["quarantine"].container_access_type == "private"
    )
    error_message = "The consumer group is on every hub; extra containers are private."
  }

  assert {
    condition = (
      azurerm_storage_management_policy.evidence[0].rule[0].actions[0].base_blob[0].delete_after_days_since_creation_greater_than == 1 &&
      azurerm_storage_management_policy.evidence[0].rule[0].filters[0].prefix_match == toset(["evidence/"])
    )
    error_message = "Evidence is deleted after its retention, and nothing else."
  }

  assert {
    condition     = length(azurerm_role_assignment.sender) == 1 && azurerm_role_assignment.sender["llm_requests/00000000-0000-0000-0000-0000000000a1"].role_definition_name == "Azure Event Hubs Data Sender"
    error_message = "Senders get Data Sender on their hub only."
  }
}

run "evidence_kept_by_default" {
  command = plan

  assert {
    condition     = length(azurerm_storage_management_policy.evidence) == 0 && length(azurerm_eventhub_consumer_group.this) == 0
    error_message = "No deletion and no extra consumer groups unless asked."
  }
}

run "rejects_deleting_evidence_before_its_retention" {
  command = plan

  variables {
    evidence_retention_days    = 30
    evidence_delete_after_days = 7
  }

  expect_failures = [var.evidence_delete_after_days]
}
