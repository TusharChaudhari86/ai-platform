# Cheapest tier that can sit in the VNet: Developer, about USD 50 a month plus
# about USD 4 for its public IP. No SLA.
apim_sku_name = "Developer_1"

# Gateway reachable from your laptop; backends reached through the VNet.
apim_virtual_network_type = "External"

publisher_name  = "AI Platform (DEV)"
publisher_email = "platform-owner@example.net"

# No metric alerts in DEV: nothing here needs a page, and the portal's
# metrics show the same signals when you look.
alerts_enabled = false
