# Copy to backend.tf after the first apply, then run:
#   terraform init -migrate-state \
#     -backend-config=../../env/dev/backend.hcl \
#     -backend-config="key=dev/01-foundation.tfstate"
terraform {
  backend "azurerm" {}
}
