# Pick a range that will not overlap UAT, a hub, on-premises or VPN ranges.
vnet_address_space = "10.20.0.0/22"

# No hub firewall in DEV: AKS egress uses its load balancer.
firewall_private_ip = null

# No private link scope yet: AKS sends telemetry over the public endpoint.
app_insights_public_ingestion_enabled = true
app_insights_public_query_enabled     = true
