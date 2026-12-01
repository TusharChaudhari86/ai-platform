# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  name                = "oai-test"
  resource_group_name = "rg-test"
  location            = "eastus"
  deployments = {
    "small-chat" = { model_name = "gpt-5-mini", model_version = "2025-08-07", sku_name = "GlobalStandard", capacity = 1 }
  }
}

run "account_uses_its_name_as_subdomain" {
  command = plan

  assert {
    condition = (
      azurerm_cognitive_account.openai.name == "oai-test" &&
      azurerm_cognitive_account.openai.custom_subdomain_name == "oai-test" &&
      azurerm_cognitive_account.openai.kind == "OpenAI"
    )
    error_message = "An Azure OpenAI account with a subdomain equal to its name."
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

run "listed_ips_and_subnets_pass_the_firewall" {
  command = plan

  variables {
    allowed_ips        = ["203.0.113.10"]
    allowed_subnet_ids = ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-apim"]
  }

  assert {
    condition = (
      azurerm_cognitive_account.openai.public_network_access_enabled &&
      toset(azurerm_cognitive_account.openai.network_acls[0].ip_rules) == toset(["203.0.113.10"]) &&
      [for r in azurerm_cognitive_account.openai.network_acls[0].virtual_network_rules : r.subnet_id] == ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet-test/subnets/snet-apim"]
    )
    error_message = "Only the listed IPs and subnets pass the firewall."
  }
}

run "deployments_follow_the_map" {
  command = plan

  assert {
    condition = (
      azurerm_cognitive_deployment.this["small-chat"].model[0].name == "gpt-5-mini" &&
      azurerm_cognitive_deployment.this["small-chat"].sku[0].name == "GlobalStandard" &&
      azurerm_cognitive_deployment.this["small-chat"].sku[0].capacity == 1 &&
      azurerm_cognitive_deployment.this["small-chat"].version_upgrade_option == "OnceCurrentVersionExpired"
    )
    error_message = "Each map entry becomes one pinned deployment."
  }
}

run "listed_principals_can_call_models" {
  command = plan

  variables {
    user_principal_ids = ["00000000-0000-0000-0000-0000000000a1"]
  }

  assert {
    condition     = azurerm_role_assignment.openai_user["00000000-0000-0000-0000-0000000000a1"].role_definition_name == "Cognitive Services OpenAI User"
    error_message = "Listed principals can call models, not change them."
  }
}

run "rejects_provisioned_deployments" {
  command = plan

  variables {
    deployments = {
      "big" = { model_name = "gpt-5-mini", model_version = "2025-08-07", sku_name = "ProvisionedManaged", capacity = 15 }
    }
  }

  expect_failures = [var.deployments]
}

run "rejects_zero_capacity" {
  command = plan

  variables {
    deployments = {
      "none" = { model_name = "gpt-5-mini", model_version = "2025-08-07", sku_name = "GlobalStandard", capacity = 0 }
    }
  }

  expect_failures = [var.deployments]
}
