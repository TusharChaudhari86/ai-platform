# State account created by the bootstrap stack. ./tf adds the key per stack.
resource_group_name  = "rg-aiplat-shared-nonprod-eus"
storage_account_name = "staiplattfnonprodeus"
container_name       = "tfstate"
use_azuread_auth     = true
