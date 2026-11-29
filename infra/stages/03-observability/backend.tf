# State lives in the account stage 1 created. Init with:
#   terraform init -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/03-observability.tfstate"
terraform {
  backend "azurerm" {}
}
