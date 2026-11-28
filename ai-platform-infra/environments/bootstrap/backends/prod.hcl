# Backend for the bootstrap root of the prod zone. No credentials here.
resource_group_name  = "rg-aiplat-prod-ops-eus"
storage_account_name = "staiplatprodtf<org-code>"
container_name       = "bootstrap"
key                  = "prod.tfstate"
use_azuread_auth     = true
