# Values every stage reads.
subscription_id = "00000000-5c4b-4000-8000-000000000001" # Azure subscription 1
tenant_id       = "00000000-5c4b-4000-8000-000000000002"
environment     = "dev"
location        = "eastus"
unique_suffix   = "tdc" # makes globally unique names, e.g. staiplatnonprodtftdc

tags = {
  owner       = "ai-platform"
  data-class  = "internal"
  cost-centre = "personal-dev"
}
