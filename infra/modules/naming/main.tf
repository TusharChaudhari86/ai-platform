# Every name comes from here, so later stages find earlier resources by name
# (plan D17). Names are added as stages need them.
locals {
  zone = var.environment == "prod" ? "prod" : "nonprod"
  rc   = var.region_codes[var.location]
  p    = var.prefix

  names = {
    # Plan D16: one group for this environment, one shared by the zone.
    rg_env    = "rg-${local.p}-${var.environment}-${local.rc}"
    rg_shared = "rg-${local.p}-${local.zone}-shared-${local.rc}"

    # Terraform state, one account per zone, in the shared group.
    state_storage   = "st${local.p}${local.zone}tf${var.unique_suffix}"
    state_container = "tfstate"
  }
}
