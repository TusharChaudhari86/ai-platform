kubernetes_version = "1.36"

# Free control plane (no SLA).
aks_sku_tier = "Free"

# One pool, one node: cheapest size AKS accepts for a system pool (2 vCPU,
# 4 GB; burstable, about USD 27 a month in eastus). Needs quota for the
# Standard Basv2 family (0 by default; request 2+ vCPUs). Smallest OS disk.
# Can grow to 2 nodes.
system_node_pool = {
  vm_size         = "Standard_B2als_v2"
  min_count       = 1
  max_count       = 2
  os_disk_size_gb = 30
}

# No separate user pool: workloads run on the system node.
user_node_pool = null

# No hub firewall: egress through the cluster's load balancer.
aks_outbound_type = "loadBalancer"

# No VPN or jump host: public API server admitted only from operator_ips
# (zone.tfvars), so kubectl and Lens work from an operator's machine with
# Entra sign-in. Changing this replaces the cluster.
private_cluster_enabled = false

# Fallback: kubectl through `az aks command invoke`.
run_command_enabled = true

# Container logs and control-plane logs would use up the workspace's 100 MB
# daily cap; both off in DEV.
container_insights_enabled = false
diagnostic_log_categories  = []

# Where mcp-gateway runs on the cluster.
mcp_gateway_namespace       = "mcp-gateway"
mcp_gateway_service_account = "mcp-gateway"

# No metric alerts in DEV: nothing here needs a page, and the portal's
# metrics show the same signals when you look.
alerts_enabled = false

# The governance gateway (repository mcp-gateway, plan D26) runs in DEV and
# signs in with this workload identity.
mcp_gateway_identity_enabled = true

# log-ingest (logging plan L3) runs in DEV next to mcp-gateway and signs in
# with this workload identity.
log_ingest_identity_enabled = true
