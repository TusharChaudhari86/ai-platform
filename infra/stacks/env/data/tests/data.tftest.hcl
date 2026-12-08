# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

override_resource {
  target          = module.key_vault.azurerm_key_vault.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.KeyVault/vaults/kv-aiplat-dev-eus"
  }
}

override_resource {
  target          = module.audit.azurerm_eventhub_namespace.this
  override_during = plan
  values = {
    id       = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.EventHub/namespaces/evhns-aiplat-dev-eus"
    identity = { principal_id = "00000000-0000-0000-0000-0000000000b2", tenant_id = "00000000-0000-0000-0000-000000000002" }
  }
}

override_resource {
  target          = module.audit.azurerm_storage_account.evidence
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Storage/storageAccounts/staiplatevdeveus"
  }
}

override_resource {
  target          = module.audit.azurerm_storage_container.evidence
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Storage/storageAccounts/staiplatevdeveus/blobServices/default/containers/evidence"
  }
}

override_resource {
  target          = module.openai.azurerm_cognitive_account.openai
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.CognitiveServices/accounts/oai-aiplat-dev-eus"
  }
}

variables {
  subscription_id     = "00000000-0000-0000-0000-000000000001"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
  zone                = "nonprod"
  environments        = ["dev", "uat"]
  environment         = "dev"
  location            = "eastus"
  tags                = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  operator_object_ids = ["00000000-0000-0000-0000-0000000000a1"]
  operator_ips        = ["203.0.113.10"]
  model_deployments = {
    "gpt-5-mini" = { model_name = "gpt-5-mini", model_version = "2025-08-07", sku_name = "GlobalStandard", capacity = 1 }
  }
}

run "data_services_carry_the_environment_names" {
  command = plan

  assert {
    condition = (
      output.key_vault.name == "kv-aiplat-dev-eus" &&
      output.event_hubs.namespace == "evhns-aiplat-dev-eus" &&
      output.event_hubs.hubs["llm_requests"] == "evh-llm-requests" &&
      output.evidence_storage == "staiplatevdeveus" &&
      output.openai.name == "oai-aiplat-dev-eus" &&
      output.openai.deployments == ["gpt-5-mini"]
    )
    error_message = "Key Vault, Event Hubs, evidence storage and Azure OpenAI follow the naming table."
  }
}

run "every_resource_logs_and_three_alerts_exist" {
  command = plan

  assert {
    condition = (
      toset(keys(output.diagnostics)) == toset(["key_vault", "event_hubs", "openai", "evidence_blobs"]) &&
      toset(output.alerts) == toset(["alert-aiplat-openaithrottled-dev-eus", "alert-aiplat-eventhubsthrottled-dev-eus", "alert-aiplat-eventhubsservererrors-dev-eus"])
    )
    error_message = "The stack owns diagnostics and alerts for its own resources."
  }
}

run "dev_values_plan_cleanly" {
  command = plan

  variables {
    operator_access_enabled              = true
    key_vault_soft_delete_retention_days = 7
    key_vault_purge_protection_enabled   = false
    event_hub_retention_days             = 1
    capture_enabled                      = false
    evidence_replication                 = "LRS"
    evidence_retention_days              = 1
    evidence_policy_locked               = false
    diagnostic_log_categories = {
      key_vault      = ["AuditEvent"]
      event_hubs     = ["OperationalLogs"]
      openai         = ["Audit"]
      evidence_blobs = ["StorageWrite", "StorageDelete"]
    }
  }

  assert {
    condition     = tolist(output.diagnostics["openai"]) == tolist(["Audit"])
    error_message = "DEV sends only the low-volume Azure OpenAI category."
  }
}

run "uat_gets_its_own_names" {
  command = plan

  variables {
    environment = "uat"
  }

  assert {
    condition     = output.key_vault.name == "kv-aiplat-uat-eus" && output.evidence_storage == "staiplatevuateus" && output.openai.name == "oai-aiplat-uat-eus"
    error_message = "UAT does not collide with DEV."
  }
}

run "alerts_can_be_turned_off" {
  command = plan

  variables {
    alerts_enabled = false
  }

  assert {
    condition     = length(output.alerts) == 0
    error_message = "alerts_enabled = false creates no alert rules (DEV)."
  }
}

run "log_pipeline_resources" {
  command = plan

  assert {
    condition = (
      module.log_dcr.streams.edge == "Custom-AiplatEdge_CL" &&
      module.log_schema.tables.pipeline.name == "AiplatPipeline_CL"
    )
    error_message = "The data collection rule declares every log table's stream."
  }
}
