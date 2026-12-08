# The log tables (logging plan section 5.2), the KQL functions dashboards query
# instead of the tables (L10), and the usage workbook (section 7).

resource "azurerm_log_analytics_workspace_table_custom_log" "this" {
  for_each = var.tables

  name              = each.value.name
  workspace_id      = var.workspace_id
  display_name      = each.value.name
  description       = "AI platform logs: ${each.key} (written by log-ingest through a data collection rule)."
  plan              = "Analytics"
  retention_in_days = var.retention_days

  dynamic "column" {
    for_each = each.value.columns

    content {
      name = column.value.name
      # Tables spell it dateTime; DCR streams (and log_schema) datetime.
      type = column.value.type == "datetime" ? "dateTime" : column.value.type
    }
  }
}

locals {
  table_names = { for key, t in var.tables : key => t.name }

  prices = join("", [
    for model in sort(keys(var.model_prices)) :
    "    \"${model}\", ${var.model_prices[model].input_per_million}, ${var.model_prices[model].cached_input_per_million}, ${var.model_prices[model].output_per_million},\n"
  ])

  # File name = function alias. Templates get the table names and the prices.
  functions = {
    for file in fileset("${path.module}/functions", "*.kql") :
    trimsuffix(file, ".kql") => templatefile("${path.module}/functions/${file}", merge(local.table_names, { prices = local.prices }))
  }
}

resource "azurerm_log_analytics_saved_search" "functions" {
  for_each = local.functions

  name                       = "aiplat-fn-${lower(each.key)}"
  log_analytics_workspace_id = var.workspace_id
  category                   = "AI platform"
  display_name               = each.key
  function_alias             = each.key
  query                      = each.value

  # The functions read the tables, which must exist first.
  depends_on = [azurerm_log_analytics_workspace_table_custom_log.this]
}

resource "azurerm_application_insights_workbook" "usage" {
  count = var.workbook == null ? 0 : 1

  # Workbook names are GUIDs; derived from the workspace so they stay stable.
  name                = uuidv5("url", "${var.workspace_id}/workbooks/aiplat-usage")
  resource_group_name = var.workbook.resource_group_name
  location            = var.workbook.location
  display_name        = var.workbook.display_name
  source_id           = lower(var.workspace_id)
  category            = "workbook"
  tags                = var.tags
  data_json           = jsonencode(local.workbook)

  depends_on = [azurerm_log_analytics_saved_search.functions]
}
