# Linked into each stack that manages Entra objects: edit it here only.
# Entra objects are tenant-wide; no subscription is involved.
provider "azuread" {
  tenant_id = var.tenant_id
}
