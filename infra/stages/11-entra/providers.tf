# Entra objects are tenant-wide; no subscription is involved.
provider "azuread" {
  tenant_id = var.tenant_id
}
