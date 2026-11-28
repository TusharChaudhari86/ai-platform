# Backend for the bootstrap root of the nonprod zone. No credentials here.
resource_group_name  = "rg-aiplat-nonprod-ops-eus"
storage_account_name = "staiplatnonprodtf<org-code>"
container_name       = "bootstrap"
key                  = "nonprod.tfstate"
use_azuread_auth     = true
