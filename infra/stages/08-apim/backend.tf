# State lives in the account stage 1 created. Init with:
#   terraform init -backend-config=../../env/dev/backend.hcl -backend-config="key=dev/08-apim.tfstate"
terraform {
  backend "azurerm" {}
}
