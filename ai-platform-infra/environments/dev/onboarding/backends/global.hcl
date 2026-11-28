# State for dev/onboarding (global). No credentials here; the pipeline authenticates with its managed identity.
resource_group_name  = "rg-aiplat-nonprod-ops-eus"
storage_account_name = "staiplatnonprodtf<org-code>"
container_name       = "dev-onboarding"
key                  = "global.tfstate"
use_azuread_auth     = true
