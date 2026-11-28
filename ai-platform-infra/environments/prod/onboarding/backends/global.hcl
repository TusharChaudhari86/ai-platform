# State for prod/onboarding (global). No credentials here; the pipeline authenticates with its managed identity.
resource_group_name  = "rg-aiplat-prod-ops-eus"
storage_account_name = "staiplatprodtf<org-code>"
container_name       = "prod-onboarding"
key                  = "global.tfstate"
use_azuread_auth     = true
