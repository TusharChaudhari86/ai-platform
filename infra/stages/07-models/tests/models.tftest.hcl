# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {
  mock_data "azurerm_subnet" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks-system"
    }
  }

  mock_data "azurerm_client_config" {
    defaults = { object_id = "00000000-0000-0000-0000-0000000000a1" }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000001"
  tenant_id       = "00000000-0000-0000-0000-000000000002"
  environment     = "dev"
  location        = "eastus"
  unique_suffix   = "acme"
  tags            = { owner = "ai-platform", data-class = "internal", cost-centre = "cc-1" }
  model_deployments = {
    "small-chat" = { model_name = "gpt-5.4-nano", model_version = "2026-03-17", sku_name = "GlobalStandard", capacity = 1 }
  }
}

run "account_lives_in_the_env_group" {
  command = plan

  assert {
    condition = (
      azurerm_cognitive_account.openai.name == "oai-aiplat-dev-eus-acme" &&
      azurerm_cognitive_account.openai.custom_subdomain_name == "oai-aiplat-dev-eus-acme" &&
      azurerm_cognitive_account.openai.resource_group_name == "rg-aiplat-dev-eus" &&
      azurerm_cognitive_account.openai.kind == "OpenAI"
    )
    error_message = "One Azure OpenAI account per environment, in its own group."
  }
}

run "entra_only_and_private_by_default" {
  command = plan

  assert {
    condition = (
      !azurerm_cognitive_account.openai.local_auth_enabled &&
      azurerm_cognitive_account.openai.outbound_network_access_restricted &&
      !azurerm_cognitive_account.openai.public_network_access_enabled &&
      azurerm_cognitive_account.openai.network_acls[0].default_action == "Deny"
    )
    error_message = "No API keys, no outbound calls, no public access by default."
  }
}

run "listed_ips_are_the_only_public_access" {
  command = plan

  variables {
    openai_allowed_ips = ["203.0.113.10"]
  }

  assert {
    condition = (
      azurerm_cognitive_account.openai.public_network_access_enabled &&
      toset(azurerm_cognitive_account.openai.network_acls[0].ip_rules) == toset(["203.0.113.10"])
    )
    error_message = "Public access only from the listed IPs."
  }
}

run "deployments_follow_the_map" {
  command = plan

  assert {
    condition = (
      azurerm_cognitive_deployment.this["small-chat"].model[0].name == "gpt-5.4-nano" &&
      azurerm_cognitive_deployment.this["small-chat"].sku[0].name == "GlobalStandard" &&
      azurerm_cognitive_deployment.this["small-chat"].sku[0].capacity == 1 &&
      azurerm_cognitive_deployment.this["small-chat"].version_upgrade_option == "OnceCurrentVersionExpired"
    )
    error_message = "Each map entry becomes one pinned deployment."
  }
}

run "applier_can_call_models" {
  command = plan

  assert {
    condition = (
      azurerm_role_assignment.openai_user.role_definition_name == "Cognitive Services OpenAI User" &&
      azurerm_role_assignment.openai_user.principal_id == "00000000-0000-0000-0000-0000000000a1"
    )
    error_message = "The person applying can call models, not change them."
  }
}

run "rejects_provisioned_deployments" {
  command = plan

  variables {
    model_deployments = {
      "big" = { model_name = "gpt-5.4-nano", model_version = "2026-03-17", sku_name = "ProvisionedManaged", capacity = 15 }
    }
  }

  expect_failures = [var.model_deployments]
}

run "rejects_zero_capacity" {
  command = plan

  variables {
    model_deployments = {
      "none" = { model_name = "gpt-5.4-nano", model_version = "2026-03-17", sku_name = "GlobalStandard", capacity = 0 }
    }
  }

  expect_failures = [var.model_deployments]
}

run "listed_subnets_pass_the_firewall" {
  command = plan

  variables {
    openai_allowed_subnets = ["apim"]
  }

  assert {
    condition = (
      azurerm_cognitive_account.openai.public_network_access_enabled &&
      [for r in azurerm_cognitive_account.openai.network_acls[0].virtual_network_rules : r.subnet_id] == ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-aiplat-dev-eus/providers/Microsoft.Network/virtualNetworks/vnet-aiplat-dev-eus/subnets/snet-aks-system"]
    )
    error_message = "APIM's subnet passes the firewall."
  }
}
