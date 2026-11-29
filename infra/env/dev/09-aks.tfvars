# Second-newest generally available minor version; patches are applied automatically.
kubernetes_version = "1.36"

# Free control plane (no SLA).
aks_sku_tier = "Free"

# One pool, one node: cheapest size AKS accepts for a system pool that this
# subscription has quota for (2 vCPU, 4 GB; about USD 50 a month). The cheaper
# Standard_B2als_v2 needs B-series v2 quota, which Azure refused to grant in
# East US. Smallest OS disk. Can grow to 2 nodes.
system_node_pool = {
  vm_size         = "Standard_D2als_v6"
  min_count       = 1
  max_count       = 2
  os_disk_size_gb = 30
}

# No separate user pool: workloads run on the system node.
user_node_pool = null

# No hub firewall (stage 2): egress through the cluster's load balancer.
aks_outbound_type = "loadBalancer"

# No VPN or jump host: run kubectl through `az aks command invoke`.
run_command_enabled = true

# Container logs would use up the workspace's 100 MB daily cap; off in DEV.
container_insights_enabled = false
