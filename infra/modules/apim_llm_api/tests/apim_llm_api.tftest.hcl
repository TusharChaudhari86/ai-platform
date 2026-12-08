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
  backend_url         = "https://oai-test.openai.azure.com/openai"
  edge_event_fragment = "aiplat-edge-event"
  model_group_ids = {
    "gpt-5-mini"    = ["00000000-0000-0000-0000-00000000011a"]
    "claude-sonnet" = ["00000000-0000-0000-0000-00000000011a", "00000000-0000-0000-0000-00000000044d"]
  }
}

run "api_is_https_only_under_ai_llm" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_api.llm.api_management_name == "apim-test" &&
      azurerm_api_management_api.llm.path == "ai/llm" &&
      azurerm_api_management_api.llm.protocols == toset(["https"]) &&
      !azurerm_api_management_api.llm.subscription_required &&
      azurerm_api_management_backend.openai.url == "https://oai-test.openai.azure.com/openai"
    )
    error_message = "HTTPS-only API at /ai/llm; Entra tokens, not subscription keys."
  }
}

run "only_stateless_inference_routes_are_published" {
  command = plan

  assert {
    condition = (
      toset([for o in azurerm_api_management_api_operation.llm : o.url_template]) == toset([
        "/v1/chat/completions",
        "/v1/embeddings",
        "/deployments/{deployment-id}/chat/completions",
        "/deployments/{deployment-id}/embeddings",
      ]) &&
      alltrue([for o in azurerm_api_management_api_operation.llm : o.method == "POST"]) &&
      alltrue([for o in azurerm_api_management_api_operation.llm : !strcontains(o.url_template, "*")])
    )
    error_message = "No wildcard and no GET: files, batches, assistants, threads, vector stores and responses are not reachable through APIM."
  }

  assert {
    condition     = can(regex("(?s)EndsWith\\(&quot;/chat/completions&quot;\\).*body\\[\"store\"\\] = false", azurerm_api_management_api_policy.llm.xml_content))
    error_message = "Chat completions are never stored on the shared account."
  }
}

run "every_exit_sends_the_edge_event" {
  command = plan

  # return-response ends the pipeline (neither outbound nor on-error runs), so
  # each one must be preceded by the fragment (logging plan L4).
  assert {
    condition = (
      length(regexall("<return-response>", azurerm_api_management_api_policy.llm.xml_content)) > 0 &&
      length(regexall("<include-fragment fragment-id=\"aiplat-edge-event\" />\\s*<return-response>", azurerm_api_management_api_policy.llm.xml_content)) == length(regexall("<return-response>", azurerm_api_management_api_policy.llm.xml_content))
    )
    error_message = "A return-response without the edge event before it."
  }

  assert {
    condition = (
      can(regex("(?s)<outbound>.*edgePhase\" value=\"outbound\".*aiplat-edge-event.*</outbound>", azurerm_api_management_api_policy.llm.xml_content)) &&
      can(regex("(?s)<on-error>.*edgePhase\" value=\"error\".*aiplat-edge-event.*</on-error>", azurerm_api_management_api_policy.llm.xml_content)) &&
      !strcontains(azurerm_api_management_api_policy.llm.xml_content, "log-to-eventhub")
    )
    error_message = "Outbound and on-error send the edge event; no other logging."
  }

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "edgeDeny\" value=\"group-grant|403\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "edgeDeny\" value=\"app-role|403\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "edgeDeny\" value=\"killswitch-global|503\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "remaining-tokens-variable-name=\"remainingTokens\"")
    )
    error_message = "Each refusal names its rule; the token limit leaves the remaining tokens for the event."
  }
}

run "policy_enforces_the_platform_rules_in_order" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<audience>00000000-0000-0000-0000-0000000000c1</audience>") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<audience>api://aiplat-platform-api-dev</audience>") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "tenant-id=\"00000000-0000-0000-0000-000000000002\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "llm.invoke") &&
      !strcontains(azurerm_api_management_api_policy.llm.xml_content, "LLM.Invoke.All") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "tokens-per-minute=\"10000\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<authentication-managed-identity resource=\"https://cognitiveservices.azure.com\" />") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "aiplat-edge-event")
    )
    error_message = "Token check, permission, token limit, managed identity and audit are all in the policy."
  }

  assert {
    condition     = can(regex("(?s){{kill-switch-global}}.*<validate-azure-ad-token.*{{kill-switch-blocklist}}.*<azure-openai-token-limit.*<authentication-managed-identity", azurerm_api_management_api_policy.llm.xml_content))
    error_message = "Order: kill switch, token, block list, token limit, managed identity."
  }
}

run "token_limit_follows_input" {
  command = plan

  variables {
    tokens_per_minute = 1000
  }

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.llm.xml_content, "tokens-per-minute=\"1000\"")
    error_message = "The limit is in the policy."
  }
}

run "rejects_a_plain_http_backend" {
  command = plan

  variables {
    backend_url = "http://oai-test.openai.azure.com/openai"
  }

  expect_failures = [var.backend_url]
}

run "users_reach_only_the_models_their_groups_grant" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, ";claude-sonnet|00000000-0000-0000-0000-00000000011a;claude-sonnet|00000000-0000-0000-0000-00000000044d;gpt-5-mini|00000000-0000-0000-0000-00000000011a;") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "MatchedParameters.GetValueOrDefault(&quot;deployment-id&quot;") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "Claims.ContainsKey(&quot;_claim_names&quot;)") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "You have no access to model ")
    )
    error_message = "A user token needs, in its groups claim, a group that grants the requested model (from the body or the deployment path); a group overage is refused, never guessed."
  }
}

run "no_grants_means_no_user_reaches_a_model" {
  command = plan

  variables {
    model_group_ids = {}
  }

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.llm.xml_content, "var grants = &quot;;&quot;;")
    error_message = "Without grants the list is empty and every user call is refused (fail closed)."
  }
}

run "rejects_a_bad_model_name" {
  command = plan

  variables {
    model_group_ids = { "gpt;5" = ["00000000-0000-0000-0000-00000000011a"] }
  }

  expect_failures = [var.model_group_ids]
}

run "apps_reach_only_the_models_they_hold_a_role_for" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "roles.Any(r =&gt; r.StartsWith(&quot;LLM.Invoke.&quot;))") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, ".Contains(&quot;LLM.Invoke.&quot; + model)") &&
      can(regex("(?s)This application has no access to model.*<azure-openai-token-limit", azurerm_api_management_api_policy.llm.xml_content))
    )
    error_message = "An app token needs some LLM.Invoke.<model> role to get in, and the role for the requested model before the token limit (D25)."
  }
}

run "response_bodies_are_plain_text_for_xml" {
  command = plan

  assert {
    condition     = length(regexall("<set-body>\\{[^}]*<[a-z]", azurerm_api_management_api_policy.llm.xml_content)) == 0
    error_message = "A literal <...> inside a JSON body is an XML element to APIM, which rejects the policy."
  }
}

run "without_a_gateway_apim_calls_the_model_with_its_own_identity" {
  command = plan

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "<authentication-managed-identity resource=\"https://cognitiveservices.azure.com\" />") &&
      !strcontains(azurerm_api_management_api_policy.llm.xml_content, "send-request")
    )
    error_message = "No gateway: APIM's managed identity to Azure OpenAI, no token exchange."
  }
}

run "with_a_gateway_apim_swaps_the_token_and_calls_the_gateway" {
  command = plan

  variables {
    gateway = {
      url                    = "http://10.20.0.251/llm/openai"
      forwarder_client_id    = "00000000-0000-0000-0000-0000000000c1"
      identity_client_id     = "00000000-0000-0000-0000-0000000000f9"
      gateway_identifier_uri = "api://aiplat-mcp-gateway-dev"
    }
  }

  assert {
    condition = (
      azurerm_api_management_backend.openai.url == "http://10.20.0.251/llm/openai" &&
      !strcontains(azurerm_api_management_api_policy.llm.xml_content, "authentication-managed-identity resource=\"https://cognitiveservices") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "client-id=\"00000000-0000-0000-0000-0000000000f9\"") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "api://aiplat-mcp-gateway-dev/.default") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "&quot;llm-obo-&quot;") &&
      can(regex("(?s)<azure-openai-token-limit.*<send-request.*<set-header name=\"x-client-app\".*<set-backend-service", azurerm_api_management_api_policy.llm.xml_content))
    )
    error_message = "With a gateway: token exchange signed by APIM's identity for the mcp-gateway API, the caller named in x-client-app, then the gateway backend (plan D26)."
  }
}

run "token_trace_is_off_by_default" {
  command = plan

  assert {
    condition     = !strcontains(azurerm_api_management_api_policy.llm.xml_content, "x-gov-apim-assertion")
    error_message = "No token trace unless asked for."
  }
}

run "token_trace_shows_the_identity_proof_without_its_signature" {
  command = plan

  variables {
    token_trace = true
    gateway = {
      url                    = "http://10.20.0.251/llm/openai"
      forwarder_client_id    = "00000000-0000-0000-0000-0000000000c1"
      identity_client_id     = "00000000-0000-0000-0000-0000000000f9"
      gateway_identifier_uri = "api://aiplat-mcp-gateway-dev"
    }
  }

  assert {
    condition = (
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "x-gov-apim-assertion") &&
      strcontains(azurerm_api_management_api_policy.llm.xml_content, "p[0] + \".\" + p[1] + \".\" + p[2].Length")
    )
    error_message = "Token trace: header and payload of APIM's assertion and only the signature's length."
  }
}
