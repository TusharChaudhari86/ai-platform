# Run: terraform init && terraform plan
# Shows every name for DEV in East US. No provider, no Azure, nothing created.
terraform {
  required_version = ">= 1.9"
}

module "dev_eastus" {
  source        = "../../modules/naming"
  zone          = "nonprod"
  environment   = "dev"
  location      = "eastus"
  unique_suffix = "acme"
}

output "zone_names" {
  value = module.dev_eastus.zone
}

output "dev_names" {
  value = module.dev_eastus.env
}
