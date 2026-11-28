resource "azurerm_api_management_logger" "llm_audit" {
  count = var.llm == null ? 0 : 1

  name                = "${var.name_prefix}-llm-audit"
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  description         = "LLM audit events to Event Hubs (metadata only)"

  eventhub {
    name                             = var.llm.audit.eventhub_name
    endpoint_uri                     = var.llm.audit.eventhub_namespace_fqdn
    user_assigned_identity_client_id = var.llm.audit.identity_client_id
  }
}

resource "azurerm_api_management_backend" "llm" {
  count = var.llm == null ? 0 : 1

  name                = "${var.name_prefix}-llm"
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  protocol            = "http"
  url                 = var.llm.backend_url
  description         = "Model backend"

  circuit_breaker_rule {
    name                       = "throttled-or-failing"
    trip_duration              = "PT1M"
    accept_retry_after_enabled = true

    failure_condition {
      count             = 5
      interval_duration = "PT1M"

      status_code_range {
        min = 429
        max = 429
      }

      status_code_range {
        min = 500
        max = 599
      }
    }
  }
}

resource "azurerm_api_management_api" "llm" {
  count = var.llm == null ? 0 : 1

  name                  = "${var.name_prefix}-llm"
  api_management_name   = var.apim.name
  resource_group_name   = var.apim.resource_group_name
  revision              = var.revision
  display_name          = "AI Platform LLM (${var.name_prefix})"
  path                  = "${local.base_path}/llm"
  protocols             = ["https"]
  api_type              = "http"
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "llm" {
  for_each = var.llm == null ? {} : { post = "POST", get = "GET" }

  operation_id        = each.key
  api_name            = azurerm_api_management_api.llm[0].name
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  display_name        = "LLM ${each.key}"
  method              = each.value
  url_template        = "/*"
}

resource "azurerm_api_management_api_policy" "llm" {
  count = var.llm == null ? 0 : 1

  api_name            = azurerm_api_management_api.llm[0].name
  api_management_name = var.apim.name
  resource_group_name = var.apim.resource_group_name
  xml_content = templatefile("${path.module}/policies/llm-api.xml.tftpl", {
    fragment_id  = local.fragment_id
    backend_id   = azurerm_api_management_backend.llm[0].name
    logger_id    = azurerm_api_management_logger.llm_audit[0].name
    standard_tpm = var.llm.standard_tokens_per_minute
    high_tpm     = var.llm.high_tokens_per_minute
    timeout      = var.llm.timeout_seconds
  })

  depends_on = [azurerm_api_management_policy_fragment.auth, azurerm_api_management_api_operation.llm]
}
