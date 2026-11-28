# Values in <angle brackets> come from M0 inventory. Validation rejects them until replaced.
zone            = "nonprod"
environments    = ["dev", "uat"]
tenant_id       = "<tenant-guid>"
subscription_id = "<nonprod-subscription-guid>"

state_account_suffix            = "<org-code>"
bootstrap_admin_group_object_id = "<pim-eligible-group-guid>"
compliance_group_object_id      = "<compliance-legal-hold-group-guid>"

primary_region = "eastus"
regions = {
  eastus = {
    address_space                 = ["<ops-vnet-cidr>"]
    agents_subnet_cidr            = "<agents-subnet-cidr>"
    private_endpoints_subnet_cidr = "<private-endpoints-subnet-cidr>"
    dns_servers                   = []
    hub_vnet_id                   = null
    egress_next_hop_ip            = "<fortinet-next-hop-ip>"
    operator_cidrs                = []
    zones                         = ["1", "2", "3"]
    blob_private_dns_zone_id      = null
  }
}

agents = {
  admin_ssh_public_key = "<ssh-public-key>"
  terraform_version    = "1.17.2"
}

tags = {
  owner       = "ai-platform"
  env         = "nonprod"
  data-class  = "internal"
  cost-centre = "<approved-code>"
}
