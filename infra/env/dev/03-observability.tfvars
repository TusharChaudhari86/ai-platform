log_retention_days = 30

# Cost guard for DEV: stop ingesting after 100 MB a day.
log_daily_quota_gb = 0.1

# No private link scope or VPN in DEV yet: AKS and mcp-gateway send telemetry
# over the public endpoint, and you query from the portal on your laptop.
# Both stay Entra-only. Turn off once stage 10 adds a private link scope.
public_ingestion_enabled = true
public_query_enabled     = true
