# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id = "<prod-subscription-guid>"
tenant_id       = "<tenant-guid>"
zone            = "prod"
location        = "eastus"
unique_suffix   = "<org-code>"

# G5: approved address space and firewall next hop for this region.
network = {
  address_space                 = ["<spoke-cidr>"]
  aro_master_subnet_cidr        = "<aro-master-cidr-/27-or-larger>"
  aro_worker_subnet_cidr        = "<aro-worker-cidr-/27-or-larger>"
  private_endpoints_subnet_cidr = "<private-endpoints-cidr>"
  hub_vnet_id                   = null # "<hub-vnet-resource-id>"
  egress_next_hop_ip            = "<fortinet-next-hop-ip>"
}

registry = {
  mode                      = "create"
  primary_location          = "eastus"
  geo_replication_locations = ["westus"]
  zone_redundancy_enabled   = true
}

tags = {
  owner       = "ai-platform"
  env         = "prod"
  data-class  = "confidential"
  cost-centre = "<approved-code>"
}
