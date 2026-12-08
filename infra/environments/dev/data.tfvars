# Operators may add Key Vault secrets and call the model from their IPs, to test.
operator_access_enabled = true

# Shortest recovery window and no purge protection, so a destroyed vault frees
# its name at once. Production keeps the defaults (90 days, protection on).
key_vault_soft_delete_retention_days = 7
key_vault_purge_protection_enabled   = false

# Cheapest tier with Capture (Basic has none): Standard, 1 throughput unit,
# about USD 22 a month whether used or not. 7-day retention is included in
# Standard at no extra cost: log-ingest catches up after the cluster was
# stopped for up to a week (logging plan L1).
event_hubs_sku           = "Standard"
event_hubs_capacity      = 1
event_hub_retention_days = 7

# Capture costs about USD 0.10 an hour (USD 73 a month); off in DEV.
capture_enabled = false

# Cheapest replication; shortest, unlocked immutability so DEV can be cleaned up.
evidence_replication    = "LRS"
evidence_retention_days = 1
evidence_policy_locked  = false

# Evidence blobs written by log-ingest are deleted once their 1-day
# immutability is over (logging plan, section 12, item 7).
evidence_delete_after_days = 1

# Cheapest chat model this subscription has quota for, on GlobalStandard (pay
# per token), smallest capacity (1 = 1,000 tokens per minute).
model_deployments = {
  "gpt-5-mini" = {
    model_name    = "gpt-5-mini"
    model_version = "2025-08-07"
    sku_name      = "GlobalStandard"
    capacity      = 1
  }
}

# Low-volume audit categories only, to stay inside the workspace's 100 MB daily cap.
diagnostic_log_categories = {
  key_vault      = ["AuditEvent"]
  event_hubs     = ["OperationalLogs"]
  openai         = ["Audit"]
  evidence_blobs = ["StorageWrite", "StorageDelete"]
}

# No metric alerts in DEV: nothing here needs a page, and the portal's
# metrics show the same signals when you look.
alerts_enabled = false
