# Diagnostics and alerts for the resources of one stack, so monitoring is owned
# by whoever owns the resource.
locals {
  diagnostics = { for key, d in var.diagnostics : key => d if length(d.log_categories) > 0 }
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  for_each = local.diagnostics

  name                       = var.diagnostic_setting_name
  target_resource_id         = each.value.target_resource_id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  dynamic "enabled_log" {
    for_each = toset(each.value.log_categories)

    content {
      category = enabled_log.value
    }
  }
}

resource "azurerm_monitor_metric_alert" "this" {
  for_each = var.alerts

  name                = format(var.alert_name_format, replace(each.key, "-", ""))
  resource_group_name = var.alert_resource_group_name
  scopes              = [each.value.scope]
  description         = each.value.description
  severity            = 2
  frequency           = "PT5M"
  window_size         = each.value.window_size
  tags                = var.tags

  criteria {
    metric_namespace = each.value.metric_namespace
    metric_name      = each.value.metric_name
    aggregation      = each.value.aggregation
    operator         = "GreaterThan"
    threshold        = each.value.threshold

    dynamic "dimension" {
      for_each = each.value.dimension == null ? [] : [each.value.dimension]

      content {
        name     = dimension.value.name
        operator = "Include"
        values   = dimension.value.values
      }
    }
  }

  action {
    action_group_id = var.action_group_id
  }

  lifecycle {
    precondition {
      condition     = var.action_group_id != null && var.alert_resource_group_name != null
      error_message = "alerts need action_group_id and alert_resource_group_name."
    }
  }
}
