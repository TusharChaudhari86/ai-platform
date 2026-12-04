# Values every stack reads, for the nonprod zone and its environments.
subscription_id = "00000000-5c4b-4000-8000-000000000001" # Azure subscription 1
tenant_id       = "00000000-5c4b-4000-8000-000000000002"
zone            = "nonprod"
environments    = ["dev", "uat"]
location        = "eastus"

tags = {
  owner       = "ai-platform"
  data-class  = "internal"
  cost-centre = "personal-dev"
}

# People who operate this zone: they get state access, registry push, cluster
# admin and (where an environment allows it) Key Vault and model access.
operator_object_ids = ["00000000-5c4b-4000-8000-000000000003"]

# Where operators work from. Two addresses: the connection switches between them.
# Update with scripts/update-my-ip.sh when one changes.
operator_ips = ["198.51.100.15", "198.51.100.11"]
