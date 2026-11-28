locals {
  prefix = var.name_prefix
  zone   = var.zone

  regions = {
    for location, region in var.regions : location => merge(region, { code = var.region_codes[location] })
  }

  # Resource groups the later roots deploy into. Bootstrap creates them so that apply
  # identities never need subscription-wide rights.
  resource_groups = merge(
    { for loc, r in local.regions : "ops-${loc}" => { name = "rg-${local.prefix}-${local.zone}-ops-${r.code}", location = loc, purpose = "ops" } },
    { for loc, r in local.regions : "landing-${loc}" => { name = "rg-${local.prefix}-${local.zone}-landing-${r.code}", location = loc, purpose = "landing" } },
    { for loc, r in local.regions : "cluster-${loc}" => { name = "rg-${local.prefix}-${local.zone}-cluster-${r.code}", location = loc, purpose = "cluster" } },
    merge({}, [
      for env in var.environments : {
        for loc, r in local.regions : "core-${env}-${loc}" => { name = "rg-${local.prefix}-${env}-core-${r.code}", location = loc, purpose = "core" }
      }
    ]...),
    { edge = { name = "rg-${local.prefix}-${local.zone}-edge", location = var.primary_region, purpose = "edge" } },
  )

  # One identity per pipeline role in every region that has agents, so a regional
  # outage does not take away the other region's ability to run Terraform.
  pipeline_roles = ["plan", "apply-infra", "apply-gateway", "apply-edge", "apply-onboarding"]

  identities = merge({}, [
    for loc, r in local.regions : {
      for role in local.pipeline_roles : "${role}-${loc}" => {
        role     = role
        location = loc
        name     = "id-${local.prefix}-${local.zone}-${role}-${r.code}"
      }
    }
  ]...)

  # Which identity writes each root's state.
  root_writer = {
    landing    = "apply-infra"
    cluster    = "apply-infra"
    core       = "apply-infra"
    gateway    = "apply-gateway"
    edge       = "apply-edge"
    onboarding = "apply-onboarding"
  }

  containers = merge(
    { bootstrap = { writer = null } },
    { for root in ["landing", "cluster", "edge"] : "${local.zone}-${root}" => { writer = local.root_writer[root] } },
    merge({}, [
      for env in var.environments : {
        for root in ["core", "gateway", "onboarding"] : "${env}-${root}" => { writer = local.root_writer[root] }
      }
    ]...),
  )

  state_account_name = "st${local.prefix}${local.zone}tf${var.state_account_suffix}"
}
