# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

variables {
  api_management_name = "apim-test"
  resource_group_name = "rg-test"
  environment         = "dev"
  tenant_id           = "00000000-0000-0000-0000-000000000002"
  audience_client_id  = "00000000-0000-0000-0000-0000000000c1"
  audience_uri        = "api://aiplat-platform-api-dev"
  kill_switch         = { global = "kill-switch-global", blocklist = "kill-switch-blocklist" }
  edge_event_fragment = "aiplat-edge-event"
  token_exchange = {
    forwarder_client_id    = "00000000-0000-0000-0000-0000000000c1"
    identity_client_id     = "00000000-0000-0000-0000-0000000000f1"
    gateway_identifier_uri = "api://aiplat-mcp-gateway-dev"
  }
  servers = {
    echo   = { backend_url = "http://10.20.0.250" }
    github = { backend_url = "http://10.20.0.251" }
  }
  server_group_ids = {
    echo = ["00000000-0000-0000-0000-00000000022b", "00000000-0000-0000-0000-00000000044d"]
  }
}

run "one_api_per_server_under_ai_mcp" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_api.mcp["echo"].path == "ai/mcp/echo" &&
      azurerm_api_management_api.mcp["github"].path == "ai/mcp/github" &&
      !azurerm_api_management_api.mcp["echo"].subscription_required &&
      azurerm_api_management_backend.mcp["github"].url == "http://10.20.0.251" &&
      length(azurerm_api_management_api_operation.mcp) == 4
    )
    error_message = "Each server gets its own path, backend, and POST and GET operations (plan D14)."
  }
}

run "policy_checks_the_front_token_before_anything_else" {
  command = plan

  assert {
    condition = (
      can(regex("(?s){{kill-switch-global}}.*<validate-azure-ad-token.*mcp\\.invoke.*MCP\\.Invoke\\.echo.*{{kill-switch-blocklist}}.*<rate-limit-by-key.*<authentication-managed-identity", azurerm_api_management_api_policy.mcp["echo"].xml_content)) &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "blocked.Contains(&quot;echo&quot;)") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<rate-limit-by-key calls=\"60\" renewal-period=\"60\"")
    )
    error_message = "Kill switch, front token, mcp permission, block list by caller or server, then the per-caller rate limit, all before the token exchange (diagram step 3)."
  }
}

run "policy_exchanges_the_front_token_without_a_secret" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<authentication-managed-identity resource=\"api://AzureADTokenExchange\" client-id=\"00000000-0000-0000-0000-0000000000f1\"") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/oauth2/v2.0/token") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "urn:ietf:params:oauth:client-assertion-type:jwt-bearer") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "on_behalf_of") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "client_credentials") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "00000000-0000-0000-0000-0000000000c1") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "api://aiplat-mcp-gateway-dev/.default") &&
      !strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "client_secret")
    )
    error_message = "APIM signs the exchange with its managed identity as the platform API: on-behalf-of for users, client credentials for apps, server token for the gateway API (diagram step 4)."
  }
}

run "policy_fails_closed_without_a_server_token" {
  command = plan

  assert {
    condition = (
      can(regex("(?s)<send-request.*<set-status code=\"502\".*<set-status code=\"403\".*<cache-store-value.*Bearer \" \\+ \\(string\\)context\\.Variables\\[\"serverToken\"\\]", azurerm_api_management_api_policy.mcp["echo"].xml_content)) &&
      !strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "MCP.Use")
    )
    error_message = "Entra unreachable: 502; exchange refused: 403; only then is the server token set (diagram step 5)."
  }
}

run "policy_forwards_only_the_server_token_and_streams" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<set-header name=\"x-client-app\" exists-action=\"override\">") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<set-header name=\"x-correlation-id\" exists-action=\"override\">") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<set-header name=\"x-aiplat-caller-id\" exists-action=\"delete\" />") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<set-header name=\"x-token-oid\" exists-action=\"delete\" />") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<forward-request timeout=\"240\" buffer-response=\"false\" />")
    )
    error_message = "Server token, caller app and correlation ID to the gateway (diagram step 6); spoofable headers removed; results streamed (step 14)."
  }
}

run "calls_per_minute_is_applied" {
  command = plan

  variables {
    calls_per_minute = 30
  }

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<rate-limit-by-key calls=\"30\"")
    error_message = "The rate limit comes from calls_per_minute."
  }
}

run "rejects_a_zero_rate_limit" {
  command = plan

  variables {
    calls_per_minute = 0
  }

  expect_failures = [var.calls_per_minute]
}

run "rejects_a_bad_gateway_uri" {
  command = plan

  variables {
    token_exchange = {
      forwarder_client_id    = "00000000-0000-0000-0000-0000000000c1"
      identity_client_id     = "00000000-0000-0000-0000-0000000000f1"
      gateway_identifier_uri = "https://gateway.example"
    }
  }

  expect_failures = [var.token_exchange]
}

run "rejects_a_bad_server_name" {
  command = plan

  variables {
    servers = { "Echo_Server" = { backend_url = "http://10.20.0.250" } }
  }

  expect_failures = [var.servers]
}

run "users_reach_only_the_servers_their_groups_grant" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "var allowed = &quot;00000000-0000-0000-0000-00000000022b,00000000-0000-0000-0000-00000000044d&quot;.Split(',');") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "Claims.ContainsKey(&quot;_claim_names&quot;)") &&
      can(regex("(?s)You have no access to MCP server echo.*<rate-limit-by-key.*<send-request", azurerm_api_management_api_policy.mcp["echo"].xml_content))
    )
    error_message = "A user token needs a group that grants this server, checked before the rate limit and the token exchange; a group overage is refused."
  }
}

run "a_server_no_group_grants_is_closed_to_users" {
  command = plan

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.mcp["github"].xml_content, "var allowed = &quot;&quot;.Split(',');")
    error_message = "Without a granting group no user reaches the server (fail closed); apps still need MCP.Invoke.github."
  }
}

run "rejects_grants_for_an_unknown_server" {
  command = plan

  variables {
    server_group_ids = { jira = ["00000000-0000-0000-0000-00000000022b"] }
  }

  expect_failures = [var.server_group_ids]
}

run "apps_need_the_role_for_this_server" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "roles.Contains(&quot;MCP.Invoke.echo&quot;)") &&
      strcontains(azurerm_api_management_api_policy.mcp["github"].xml_content, "roles.Contains(&quot;MCP.Invoke.github&quot;)") &&
      !strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "MCP.Invoke.All")
    )
    error_message = "Each server's API accepts only its own app role, MCP.Invoke.<server> (D25)."
  }
}

run "response_bodies_are_plain_text_for_xml" {
  command = plan

  assert {
    condition     = length(regexall("<set-body>\\{[^}]*<[a-z]", azurerm_api_management_api_policy.mcp["echo"].xml_content)) == 0
    error_message = "A literal <...> inside a JSON body is an XML element to APIM, which rejects the policy."
  }
}

run "token_trace_is_off_by_default" {
  command = plan

  assert {
    condition     = !strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "x-gov-apim-assertion")
    error_message = "No token trace unless asked for."
  }
}

run "token_trace_shows_the_identity_proof_without_its_signature" {
  command = plan

  variables {
    token_trace = true
  }

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "x-gov-apim-assertion") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "p[0] + \".\" + p[1] + \".\" + p[2].Length")
    )
    error_message = "Token trace: header and payload of APIM's assertion and only the signature's length."
  }
}

run "every_exit_sends_the_edge_event" {
  command = plan

  # return-response ends the pipeline (neither outbound nor on-error runs), so
  # each one must be preceded by the fragment (logging plan L4).
  assert {
    condition = alltrue([
      for p in azurerm_api_management_api_policy.mcp :
      length(regexall("<include-fragment fragment-id=\"aiplat-edge-event\" />\\s*<return-response>", p.xml_content)) == length(regexall("<return-response>", p.xml_content)) &&
      can(regex("(?s)<outbound>.*edgePhase\" value=\"outbound\".*aiplat-edge-event.*</outbound>", p.xml_content)) &&
      can(regex("(?s)<on-error>.*edgePhase\" value=\"error\".*aiplat-edge-event.*</on-error>", p.xml_content))
    ])
    error_message = "Every exit of every MCP policy sends the edge event."
  }

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "<set-variable name=\"edgeServer\" value=\"echo\" />") &&
      strcontains(azurerm_api_management_api_policy.mcp["echo"].xml_content, "edgeDeny\" value=\"group-grant|403\"")
    )
    error_message = "Events name the server and the refusing rule."
  }
}
