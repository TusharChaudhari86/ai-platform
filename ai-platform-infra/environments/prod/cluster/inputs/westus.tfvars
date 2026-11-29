# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id = "<prod-subscription-guid>"
tenant_id       = "<tenant-guid>"
zone            = "prod"
location        = "westus"
unique_suffix   = "<org-code>"
environments    = ["prod"]

registry_primary_location = "eastus"

# Version from M0 inventory (*-aks-versions.json). CIDRs, FIPS and the DNS zone
# are fixed at creation. The network team grants the landing output
# aks_control_plane_identity Private DNS Zone Contributor on this zone first.
cluster = {
  kubernetes_version         = "<aks-version>"
  private_dns_zone_id        = "<central-privatelink.westus.azmk8s.io-zone-id>"
  admin_group_object_ids     = ["<prod-cluster-admin-group-guid>"]
  log_analytics_workspace_id = "<landing-output-log_analytics_workspace_id>"
}

tags = {
  owner       = "ai-platform"
  env         = "prod"
  data-class  = "confidential"
  cost-centre = "<approved-code>"
}
