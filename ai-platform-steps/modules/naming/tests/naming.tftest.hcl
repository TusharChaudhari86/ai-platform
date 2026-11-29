# No provider and no Azure: `command = plan` evaluates locals and outputs only.

variables {
  zone          = "nonprod"
  environment   = "dev"
  location      = "eastus"
  unique_suffix = "acme"
}

run "zone_names_follow_the_pattern" {
  command = plan

  assert {
    condition     = output.zone.rg_landing == "rg-aiplat-nonprod-landing-eus"
    error_message = "Landing resource group name is wrong: ${output.zone.rg_landing}"
  }

  assert {
    condition     = output.zone.front_door == "afd-aiplat-nonprod"
    error_message = "Front Door is one per zone, with no region code."
  }
}

run "env_names_are_unique_and_short_enough" {
  command = plan

  assert {
    condition     = output.env.key_vault == "kvaiplatdeveusacme" && length(output.env.key_vault) <= 24
    error_message = "Key Vault name is wrong or too long: ${output.env.key_vault}"
  }

  assert {
    condition     = output.env.audit_storage == "staiplatdevaeusacme"
    error_message = "Storage name must be lowercase letters and digits only."
  }
}

run "west_region_changes_only_the_region_code" {
  command = plan

  variables {
    zone        = "prod"
    environment = "prod"
    location    = "westus"
  }

  assert {
    condition     = output.region_code == "wus" && output.env.rg_core == "rg-aiplat-prod-core-wus"
    error_message = "West US names must use the wus code."
  }
}

run "rejects_unknown_zone" {
  command = plan

  variables {
    zone = "staging"
  }

  expect_failures = [var.zone]
}

run "rejects_names_over_24_characters" {
  command = plan

  variables {
    prefix        = "aiplatform"
    unique_suffix = "acme01"
  }

  expect_failures = [output.env]
}

run "env_names_need_an_environment" {
  command = plan

  variables {
    environment = null
  }

  expect_failures = [output.env]
}
