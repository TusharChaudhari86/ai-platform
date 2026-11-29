# Filled from stage 1's "backend" output. The key is passed per stage on the command line.
resource_group_name  = "rg-aiplat-nonprod-shared-eus"
storage_account_name = "staiplatnonprodtf<org-code>"
container_name       = "tfstate"
use_azuread_auth     = true
