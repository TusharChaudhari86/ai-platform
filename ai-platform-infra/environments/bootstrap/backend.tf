# Partial configuration. Values come from backends/<zone>.hcl.
# The very first apply uses local state; see README.md.
terraform {
  backend "azurerm" {}
}
