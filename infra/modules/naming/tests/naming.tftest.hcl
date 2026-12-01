variables {
  environment   = "dev"
  location      = "eastus"
  unique_suffix = "acme"
}

run "dev_gets_its_own_group_and_the_nonprod_shared_group" {
  command = plan

  assert {
    condition     = output.names.rg_env == "rg-aiplat-dev-eus" && output.names.rg_shared == "rg-aiplat-nonprod-shared-eus"
    error_message = "DEV group or shared group name is wrong."
  }

  assert {
    condition     = output.names.state_storage == "staiplatnonprodtfacme" && output.zone == "nonprod"
    error_message = "State storage belongs to the nonprod zone."
  }
}

run "network_names_follow_the_environment" {
  command = plan

  assert {
    condition = (
      output.names.vnet == "vnet-aiplat-dev-eus" &&
      output.names.route_table == "rt-aiplat-dev-eus" &&
      output.names.subnets == { aks_system = "snet-aks-system", aks_user = "snet-aks-user", private_endpoints = "snet-private-endpoints", apim = "snet-apim" } &&
      output.names.nsgs["aks_user"] == "nsg-aiplat-dev-eus-aks-user"
    )
    error_message = "Network names are wrong."
  }
}

run "observability_names_split_shared_and_env" {
  command = plan

  assert {
    condition     = output.names.log_analytics == "log-aiplat-nonprod-eus" && output.names.app_insights == "appi-aiplat-dev-eus"
    error_message = "The workspace is per zone; App Insights is per environment."
  }
}

run "registry_is_per_zone" {
  command = plan

  assert {
    condition     = output.names.registry == "acraiplatnonprodacme"
    error_message = "One registry per zone, letters and digits only."
  }
}

run "key_vault_is_per_environment" {
  command = plan

  assert {
    condition     = output.names.key_vault == "kv-aiplat-dev-eus-acme"
    error_message = "One Key Vault per environment."
  }
}

run "audit_names_are_per_environment" {
  command = plan

  assert {
    condition = (
      output.names.event_hubs_namespace == "evhns-aiplat-dev-eus-acme" &&
      output.names.event_hubs == { mcp_exchanges = "mcp-exchanges", llm_requests = "llm-requests" } &&
      output.names.evidence_storage == "staiplatdevevacme"
    )
    error_message = "Audit names are wrong."
  }
}

run "openai_is_per_environment" {
  command = plan

  assert {
    condition     = output.names.openai == "oai-aiplat-dev-eus-acme"
    error_message = "One Azure OpenAI account per environment."
  }
}

run "apim_is_per_zone" {
  command = plan

  assert {
    condition     = output.names.apim == "apim-aiplat-nonprod-eus-acme" && output.names.apim_public_ip == "pip-aiplat-nonprod-eus-apim"
    error_message = "One APIM per zone, shared by DEV and UAT."
  }
}

run "aks_names_are_per_environment" {
  command = plan

  assert {
    condition = (
      output.names.aks == "aks-aiplat-dev-eus" &&
      output.names.aks_node_rg == "rg-aiplat-dev-eus-aks-nodes" &&
      output.names.aks_identity == "id-aiplat-dev-eus-aks" &&
      output.names.aks_kubelet_identity == "id-aiplat-dev-eus-aks-kubelet"
    )
    error_message = "AKS names are wrong."
  }
}

run "entra_and_identity_names_carry_the_environment" {
  command = plan

  assert {
    condition = (
      output.names.platform_api == "aiplat-dev-platform-api" &&
      output.names.platform_api_uri == "api://aiplat-dev-platform-api" &&
      output.names.vdi_client == "aiplat-dev-vdi-client" &&
      output.names.mcp_gateway_identity == "id-aiplat-dev-eus-mcp-gateway"
    )
    error_message = "Entra and identity names are wrong."
  }
}

run "rejects_a_key_vault_name_over_24_characters" {
  command = plan

  variables {
    environment   = "prod"
    location      = "westus3"
    unique_suffix = "acme01"
  }

  expect_failures = [output.names]
}

run "uat_shares_the_nonprod_group_and_prod_does_not" {
  command = plan

  variables {
    environment = "uat"
  }

  assert {
    condition     = output.names.rg_env == "rg-aiplat-uat-eus" && output.names.rg_shared == "rg-aiplat-nonprod-shared-eus"
    error_message = "UAT has its own group and shares the nonprod shared group with DEV."
  }
}

run "prod_has_its_own_shared_group" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = output.names.rg_shared == "rg-aiplat-prod-shared-eus" && output.names.state_storage == "staiplatprodtfacme"
    error_message = "Production never shares resources with nonprod (plan D5)."
  }
}

run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  expect_failures = [var.environment]
}

run "rejects_unknown_region" {
  command = plan

  variables {
    location = "northeurope"
  }

  expect_failures = [var.location]
}

run "rejects_names_over_24_characters" {
  command = plan

  variables {
    prefix        = "aiplatform"
    unique_suffix = "acme01"
  }

  expect_failures = [output.names]
}
