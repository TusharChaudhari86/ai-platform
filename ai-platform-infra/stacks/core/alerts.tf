# Infrastructure alerts. Application signals in plan §9.2 (Varonis timeouts,
# fail-open count, outbox backlog, authorisation spikes) come from gateway
# telemetry and are added as log alerts once the gateway emits them.
resource "azurerm_monitor_action_group" "platform" {
  name                = "ag-${local.env_names.namespace}-${module.names.region_code}"
  resource_group_name = local.rg
  short_name          = substr(replace("ai${var.environment}${module.names.region_code}", "-", ""), 0, 12)
  tags                = var.tags

  dynamic "email_receiver" {
    for_each = var.alert_emails

    content {
      name                    = email_receiver.key
      email_address           = email_receiver.value
      use_common_alert_schema = true
    }
  }
}

locals {
  metric_alerts = {
    eventhub-throttled = { scope = module.audit.namespace_id, namespace = "Microsoft.EventHub/namespaces", metric = "ThrottledRequests", aggregation = "Total", operator = "GreaterThan", threshold = 0, severity = 2 }
    eventhub-errors    = { scope = module.audit.namespace_id, namespace = "Microsoft.EventHub/namespaces", metric = "ServerErrors", aggregation = "Total", operator = "GreaterThan", threshold = 0, severity = 1 }
    capture-backlog    = { scope = module.audit.namespace_id, namespace = "Microsoft.EventHub/namespaces", metric = "CaptureBacklog", aggregation = "Maximum", operator = "GreaterThan", threshold = 1000, severity = 1 }
    vault-availability = { scope = module.key_vault.id, namespace = "Microsoft.KeyVault/vaults", metric = "Availability", aggregation = "Average", operator = "LessThan", threshold = 99, severity = 1 }
  }
}

resource "azurerm_monitor_metric_alert" "platform" {
  for_each = local.metric_alerts

  name                = "alert-${local.env_names.namespace}-${module.names.region_code}-${each.key}"
  resource_group_name = local.rg
  scopes              = [each.value.scope]
  severity            = each.value.severity
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = each.value.namespace
    metric_name      = each.value.metric
    aggregation      = each.value.aggregation
    operator         = each.value.operator
    threshold        = each.value.threshold
  }

  action {
    action_group_id = azurerm_monitor_action_group.platform.id
  }
}
