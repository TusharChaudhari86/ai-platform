# Low-volume audit logs only, to stay inside the workspace's 100 MB daily cap
# (stage 3). AKS control-plane logs are off in DEV: kube-audit alone can exceed
# the cap. Metrics are not exported (no AllMetrics).
diagnostic_log_categories = {
  key_vault      = ["AuditEvent"]
  apim           = ["GatewayLogs"]
  openai         = ["Audit"]
  event_hubs     = ["OperationalLogs"]
  aks            = []
  registry       = ["ContainerRegistryLoginEvents"]
  state_blobs    = ["StorageWrite", "StorageDelete"]
  evidence_blobs = ["StorageWrite", "StorageDelete"]
}

# Your Azure sign-in address.
alert_email = "platform-owner@example.net"

# USD 150 a month for the whole subscription; warnings at 80% and 100% of
# actual cost and 100% of forecast.
monthly_budget    = 150
budget_start_date = "2026-12-01"
