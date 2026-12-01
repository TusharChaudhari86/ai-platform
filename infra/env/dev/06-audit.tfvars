# Cheapest tier with Capture (Basic has none): Standard, 1 throughput unit,
# about USD 22 a month whether used or not.
event_hubs_sku      = "Standard"
event_hubs_capacity = 1

# Shortest retention; Capture keeps the long-term copy.
event_hub_retention_days = 1

# Cheapest replication.
evidence_replication = "LRS"

# mcp-gateway on AKS and the APIM logger send events through the subnets'
# Event Hubs service endpoint; mcp-gateway writes its outbox through the
# Storage service endpoint.
event_hubs_allowed_subnets = ["aks_system", "aks_user", "apim"]
evidence_allowed_subnets   = ["aks_system", "aks_user"]

# Capture costs about USD 0.10 an hour (USD 73 a month) on Standard; off in DEV.
# Turn on while testing the evidence path, then off again.
capture_enabled = false
