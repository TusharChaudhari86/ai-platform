# No other VNets in the subscription, so any private range works. Pick one that
# will not overlap a future hub, on-premises or VPN range.
vnet_address_space = "10.20.0.0/22"

# No hub firewall in DEV: AKS egress uses its load balancer.
# Set to the firewall's private IP once a hub exists and is peered.
firewall_private_ip = null
