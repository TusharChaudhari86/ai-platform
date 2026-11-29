# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id = "<nonprod-subscription-guid>"
tenant_id       = "<tenant-guid>"
zone            = "nonprod"
location        = "eastus"
unique_suffix   = "<org-code>"

# G5: approved address space and firewall next hop for this region.
network = {
  address_space                 = ["<spoke-cidr>"]
  aks_system_subnet_cidr        = "<aks-system-cidr-/27-or-larger>"
  aks_user_subnet_cidr          = "<aks-user-cidr-/26-or-larger>"
  private_endpoints_subnet_cidr = "<private-endpoints-cidr>"
  hub_vnet_id                   = null # "<hub-vnet-resource-id>"
  egress_next_hop_ip            = "<fortinet-next-hop-ip>"
}

registry = {
  mode                      = "create"
  primary_location          = "eastus"
  geo_replication_locations = []
  zone_redundancy_enabled   = true
}

tags = {
  owner       = "ai-platform"
  env         = "nonprod"
  data-class  = "internal"
  cost-centre = "<approved-code>"
}
