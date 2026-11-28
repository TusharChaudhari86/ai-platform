variables {
  zone          = "nonprod"
  environment   = "dev"
  location      = "eastus"
  unique_suffix = "acme"
}

run "names_match_bootstrap_conventions" {
  command = plan

  assert {
    condition = (
      output.zone.rg_landing == "rg-aiplat-nonprod-landing-eus" &&
      output.zone.rg_cluster == "rg-aiplat-nonprod-cluster-eus" &&
      output.zone.rg_edge == "rg-aiplat-nonprod-edge" &&
      output.env.rg_core == "rg-aiplat-dev-core-eus"
    )
    error_message = "Resource group names must match those bootstrap creates."
  }
}

run "length_limited_names_fit_azure_limits" {
  command = plan

  variables {
    zone          = "prod"
    environment   = "prod"
    location      = "westus3"
    unique_suffix = "acme01"
  }

  assert {
    condition = (
      length(output.env.key_vault) <= 24 &&
      length(output.env.audit_storage) <= 24 &&
      length(output.zone.acr) <= 50 &&
      can(regex("^[a-z0-9]+$", output.env.audit_storage))
    )
    error_message = "Key Vault and storage names must fit Azure length and character rules."
  }
}

run "zone_only_callers_get_no_env_names" {
  command = plan

  variables {
    environment = null
  }

  assert {
    condition     = length(output.env) == 0
    error_message = "Environment names must be empty without an environment."
  }
}

run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "sit"
  }

  expect_failures = [var.environment]
}

run "rejects_names_over_azure_limits" {
  command = plan

  variables {
    prefix        = "aiplatform"
    zone          = "prod"
    environment   = "prod"
    location      = "westus3"
    unique_suffix = "acme01"
  }

  expect_failures = [output.env]
}
