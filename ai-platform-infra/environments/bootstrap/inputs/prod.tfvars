# Values in <angle brackets> come from M0 inventory. Validation rejects them until replaced.
zone            = "prod"
environments    = ["prod"]
tenant_id       = "<tenant-guid>"
subscription_id = "<prod-subscription-guid>"

state_account_suffix            = "<org-code>"
bootstrap_admin_group_object_id = "<pim-eligible-group-guid>"
compliance_group_object_id      = "<compliance-legal-hold-group-guid>"

primary_region = "eastus"
regions = {
  eastus = {
    address_space                 = ["<ops-vnet-cidr-eastus>"]
    agents_subnet_cidr            = "<agents-subnet-cidr-eastus>"
    private_endpoints_subnet_cidr = "<private-endpoints-subnet-cidr-eastus>"
    hub_vnet_id                   = null
    egress_next_hop_ip            = "<fortinet-next-hop-ip-eastus>"
    zones                         = ["1", "2", "3"]
  }
  # West US has no availability zones (G8).
  westus = {
    address_space                 = ["<ops-vnet-cidr-westus>"]
    agents_subnet_cidr            = "<agents-subnet-cidr-westus>"
    private_endpoints_subnet_cidr = "<private-endpoints-subnet-cidr-westus>"
    hub_vnet_id                   = null
    egress_next_hop_ip            = "<fortinet-next-hop-ip-westus>"
    zones                         = []
  }
}

agents = {
  admin_ssh_public_key = "<ssh-public-key>"
  terraform_version    = "1.17.2"
}

tags = {
  owner       = "ai-platform"
  env         = "prod"
  data-class  = "confidential"
  cost-centre = "<approved-code>"
}
