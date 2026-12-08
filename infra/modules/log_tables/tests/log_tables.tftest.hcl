# Mocked provider: no Azure login, nothing created.
mock_provider "azurerm" {}

run "schema" {
  module {
    source = "../log_schema"
  }

  variables {
    table_names = {
      edge          = "AiplatEdge_CL"
      gateway       = "AiplatGateway_CL"
      evidence      = "AiplatEvidence_CL"
      access_change = "AiplatAccessChange_CL"
      pipeline      = "AiplatPipeline_CL"
    }
  }
}

variables {
  workspace_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.OperationalInsights/workspaces/log-test"
}

run "tables_follow_the_schema" {
  command = plan

  variables {
    tables = run.schema.tables
  }

  assert {
    condition = (
      length(azurerm_log_analytics_workspace_table_custom_log.this) == 5 &&
      azurerm_log_analytics_workspace_table_custom_log.this["edge"].name == "AiplatEdge_CL" &&
      azurerm_log_analytics_workspace_table_custom_log.this["edge"].plan == "Analytics" &&
      length(azurerm_log_analytics_workspace_table_custom_log.this["edge"].column) == length(run.schema.tables.edge.columns)
    )
    error_message = "One Analytics table per schema entry, with every column."
  }

  assert {
    condition     = length(azurerm_application_insights_workbook.usage) == 0
    error_message = "No workbook unless asked for."
  }
}

run "functions_name_the_tables" {
  command = plan

  variables {
    tables = run.schema.tables
  }

  assert {
    condition = (
      contains(output.functions, "AiplatTokenUsage") &&
      contains(output.functions, "AiplatAuthorization") &&
      strcontains(azurerm_log_analytics_saved_search.functions["AiplatTokenUsage"].query, "AiplatEdge_CL") &&
      alltrue([for f in azurerm_log_analytics_saved_search.functions : f.function_alias == f.display_name])
    )
    error_message = "Functions are templated with the table names."
  }

  assert {
    condition     = !strcontains(azurerm_log_analytics_saved_search.functions["AiplatModelPrices"].query, "\"")
    error_message = "No prices: an empty price table."
  }
}

run "prices_and_workbook" {
  command = plan

  variables {
    tables       = run.schema.tables
    model_prices = { "gpt-test" = { input_per_million = 1, cached_input_per_million = 0.1, output_per_million = 4 } }
    workbook     = { resource_group_name = "rg-test", location = "eastus", display_name = "AI platform usage" }
  }

  assert {
    condition     = strcontains(azurerm_log_analytics_saved_search.functions["AiplatModelPrices"].query, "\"gpt-test\", 1, 0.1, 4,")
    error_message = "Prices become rows of the price table."
  }

  assert {
    condition = (
      length(azurerm_application_insights_workbook.usage) == 1 &&
      can(regex("^[0-9a-f-]{36}$", azurerm_application_insights_workbook.usage[0].name)) &&
      length(jsondecode(azurerm_application_insights_workbook.usage[0].data_json).items) > 20
    )
    error_message = "One workbook, GUID name, every tab's items."
  }
}

run "rejects_bad_model_name" {
  command = plan

  variables {
    tables       = run.schema.tables
    model_prices = { "bad model" = { input_per_million = 1, cached_input_per_million = 0, output_per_million = 1 } }
  }

  expect_failures = [var.model_prices]
}
