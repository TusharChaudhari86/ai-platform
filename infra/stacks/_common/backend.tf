# Linked into every stack: edit it here only.
# ./tf supplies the account (environments/<zone>/backend.hcl) and the key
# (<target>/<stack>.tfstate) at init, so a stack can never use another's state.
terraform {
  backend "azurerm" {}
}
