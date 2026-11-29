# Cheapest tier with Capture (Basic has none): Standard, 1 throughput unit,
# about USD 22 a month whether used or not.
event_hubs_sku      = "Standard"
event_hubs_capacity = 1

# Shortest retention; Capture keeps the long-term copy.
event_hub_retention_days = 1

# Cheapest replication.
evidence_replication = "LRS"
