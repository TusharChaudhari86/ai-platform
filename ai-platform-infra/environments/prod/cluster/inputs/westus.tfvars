# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id = "<prod-subscription-guid>"
tenant_id       = "<tenant-guid>"
zone            = "prod"
location        = "westus"
unique_suffix   = "<org-code>"
environments    = ["prod"]

# Fixed at creation. Version from M0 inventory (*-aro-versions.json).
cluster = {
  domain  = "aiplat-prod-westus"
  version = "<openshift-version>"
}

resource_provider_object_id = "<aro-resource-provider-object-id>"
# pull_secret comes from the pipeline as TF_VAR_pull_secret, never from this file.

tags = {
  owner       = "ai-platform"
  env         = "prod"
  data-class  = "confidential"
  cost-centre = "<approved-code>"
}
