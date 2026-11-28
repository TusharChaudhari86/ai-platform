# Values in <angle brackets> come from M0 inventory or the gate named beside them.
subscription_id = "<nonprod-subscription-guid>"
tenant_id       = "<tenant-guid>"
zone            = "nonprod"
location        = "eastus"
unique_suffix   = "<org-code>"
environments    = ["dev", "uat"]

# Fixed at creation. Version from M0 inventory (*-aro-versions.json).
cluster = {
  domain  = "aiplat-nonprod-eastus"
  version = "<openshift-version>"
}

resource_provider_object_id = "<aro-resource-provider-object-id>"
# pull_secret comes from the pipeline as TF_VAR_pull_secret, never from this file.

tags = {
  owner       = "ai-platform"
  env         = "nonprod"
  data-class  = "internal"
  cost-centre = "<approved-code>"
}
