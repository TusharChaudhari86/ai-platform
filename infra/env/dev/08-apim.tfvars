# Cheapest tier that can sit in the VNet: Developer, about USD 50 a month plus
# about USD 4 for its public IP. No SLA; fine for learning.
apim_sku_name = "Developer_1"

# Gateway reachable from your laptop; backends reached through the VNet.
apim_virtual_network_type = "External"

publisher_name  = "AI Platform (DEV)"
publisher_email = "ai-platform@example.com" # replace with a mailbox you read, if you want APIM notices
