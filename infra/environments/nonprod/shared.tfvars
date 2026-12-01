log_retention_days = 30

# Cost guard: stop ingesting after 100 MB a day.
log_daily_quota_gb = 0.1

# No private link scope or VPN yet: telemetry arrives over the public endpoint
# and you query from the portal. Both stay Entra-only.
log_public_ingestion_enabled = true
log_public_query_enabled     = true

# Standard to save cost (about USD 20 a month instead of 50). Always reachable
# from the internet, Entra sign-in only; no IP rules, no private endpoint.
registry_sku = "Standard"

# Alerts and budget warnings go to your Azure sign-in address.
alert_email = "platform-owner@example.net"

# USD 150 a month for the whole subscription; warnings at 80% and 100% of
# actual cost and 100% of forecast.
monthly_budget    = 150
budget_start_date = "2026-12-01"

# Low-volume audit categories only, to stay inside the 100 MB daily cap.
diagnostic_log_categories = {
  registry    = ["ContainerRegistryLoginEvents"]
  state_blobs = ["StorageWrite", "StorageDelete"]
}
