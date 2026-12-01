module "names" {
  source        = "../../modules/naming"
  environment   = var.environment
  location      = var.location
  unique_suffix = var.unique_suffix
}

locals {
  names = module.names.names
  tags  = merge(var.tags, { env = var.environment })

  # IDs built from names (plan D17); nothing is read from other states.
  sub       = "/subscriptions/${var.subscription_id}"
  rg_env    = "${local.sub}/resourceGroups/${local.names.rg_env}"
  rg_shared = "${local.sub}/resourceGroups/${local.names.rg_shared}"

  workspace_id = "${local.rg_shared}/providers/Microsoft.OperationalInsights/workspaces/${local.names.log_analytics}"

  resource_ids = {
    key_vault      = "${local.rg_env}/providers/Microsoft.KeyVault/vaults/${local.names.key_vault}"
    apim           = "${local.rg_shared}/providers/Microsoft.ApiManagement/service/${local.names.apim}"
    openai         = "${local.rg_env}/providers/Microsoft.CognitiveServices/accounts/${local.names.openai}"
    event_hubs     = "${local.rg_env}/providers/Microsoft.EventHub/namespaces/${local.names.event_hubs_namespace}"
    aks            = "${local.rg_env}/providers/Microsoft.ContainerService/managedClusters/${local.names.aks}"
    registry       = "${local.rg_shared}/providers/Microsoft.ContainerRegistry/registries/${local.names.registry}"
    state_blobs    = "${local.rg_shared}/providers/Microsoft.Storage/storageAccounts/${local.names.state_storage}/blobServices/default"
    evidence_blobs = "${local.rg_env}/providers/Microsoft.Storage/storageAccounts/${local.names.evidence_storage}/blobServices/default"
  }

  diagnostics = { for k, categories in var.diagnostic_log_categories : k => categories if length(categories) > 0 }
}

# --- Logs to the workspace (stage 3) --------------------------------------------

resource "azurerm_monitor_diagnostic_setting" "this" {
  for_each = local.diagnostics

  name                       = "to-${local.names.log_analytics}"
  target_resource_id         = local.resource_ids[each.key]
  log_analytics_workspace_id = local.workspace_id

  dynamic "enabled_log" {
    for_each = toset(each.value)

    content {
      category = enabled_log.value
    }
  }
}

# --- Where alerts go --------------------------------------------------------------

resource "azurerm_monitor_action_group" "this" {
  name                = "ag-${local.names.platform_api}"
  resource_group_name = local.names.rg_env
  short_name          = substr("aiplat-${var.environment}", 0, 12)
  tags                = local.tags

  email_receiver {
    name                    = "platform-owner"
    email_address           = var.alert_email
    use_common_alert_schema = true
  }
}

# --- Alerts: one per failure that needs a person --------------------------------

locals {
  alerts = {
    apim-5xx = {
      scope       = local.resource_ids.apim
      description = "APIM returned more than 5 server errors in 5 minutes."
      namespace   = "Microsoft.ApiManagement/service"
      metric      = "Requests"
      aggregation = "Total"
      threshold   = 5
      dimension   = { name = "GatewayResponseCodeCategory", values = ["5XX"] }
    }
    openai-throttled = {
      scope       = local.resource_ids.openai
      description = "Azure OpenAI throttled more than 5 requests in 5 minutes (quota or tokens-per-minute reached)."
      namespace   = "Microsoft.CognitiveServices/accounts"
      metric      = "AzureOpenAIRequests"
      aggregation = "Total"
      threshold   = 5
      dimension   = { name = "StatusCode", values = ["429"] }
    }
    event-hubs-throttled = {
      scope       = local.resource_ids.event_hubs
      description = "Event Hubs throttled audit writes: throughput units are too few."
      namespace   = "Microsoft.EventHub/namespaces"
      metric      = "ThrottledRequests"
      aggregation = "Total"
      threshold   = 0
      dimension   = null
    }
    event-hubs-server-errors = {
      scope       = local.resource_ids.event_hubs
      description = "Event Hubs returned server errors; audit events may be waiting in the outbox."
      namespace   = "Microsoft.EventHub/namespaces"
      metric      = "ServerErrors"
      aggregation = "Total"
      threshold   = 0
      dimension   = null
    }
    aks-node-not-ready = {
      scope       = local.resource_ids.aks
      description = "An AKS node has been NotReady for 15 minutes."
      namespace   = "Microsoft.ContainerService/managedClusters"
      metric      = "kube_node_status_condition"
      aggregation = "Average"
      threshold   = 0
      dimension   = { name = "status2", values = ["NotReady"] }
    }
  }
}

resource "azurerm_monitor_metric_alert" "this" {
  for_each = local.alerts

  name                = "alert-${local.names.platform_api}-${each.key}"
  resource_group_name = local.names.rg_env
  scopes              = [each.value.scope]
  description         = each.value.description
  severity            = 2
  frequency           = "PT5M"
  window_size         = each.key == "aks-node-not-ready" ? "PT15M" : "PT5M"
  tags                = local.tags

  criteria {
    metric_namespace = each.value.namespace
    metric_name      = each.value.metric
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
    action_group_id = azurerm_monitor_action_group.this.id
  }
}

# --- Budget on the subscription --------------------------------------------------

resource "azurerm_consumption_budget_subscription" "this" {
  name            = "budget-${local.names.platform_api}"
  subscription_id = local.sub
  amount          = var.monthly_budget
  time_grain      = "Monthly"

  time_period {
    start_date = "${var.budget_start_date}T00:00:00Z"
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 80
    threshold_type = "Actual"
    contact_emails = [var.alert_email]
    contact_groups = [azurerm_monitor_action_group.this.id]
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 100
    threshold_type = "Actual"
    contact_emails = [var.alert_email]
    contact_groups = [azurerm_monitor_action_group.this.id]
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 100
    threshold_type = "Forecasted"
    contact_emails = [var.alert_email]
    contact_groups = [azurerm_monitor_action_group.this.id]
  }

  # Azure keeps the start date of an existing budget fixed.
  lifecycle {
    ignore_changes = [time_period]
  }
}
