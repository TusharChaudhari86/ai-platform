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
  name                = "dcr-test"
  resource_group_name = "rg-test"
  location            = "eastus"
  workspace_id        = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-test/providers/Microsoft.OperationalInsights/workspaces/log-test"
}

run "direct_rule_with_one_stream_and_flow_per_table" {
  command = plan

  variables {
    tables = run.schema.tables
  }

  assert {
    condition = (
      azurerm_monitor_data_collection_rule.this.kind == "Direct" &&
      azurerm_monitor_data_collection_rule.this.data_collection_endpoint_id == null &&
      length(azurerm_monitor_data_collection_rule.this.stream_declaration) == 5 &&
      length(azurerm_monitor_data_collection_rule.this.data_flow) == 5
    )
    error_message = "A Direct rule, no DCE, one stream and one flow per table."
  }

  assert {
    condition = alltrue([
      for f in azurerm_monitor_data_collection_rule.this.data_flow :
      f.transform_kql == "source" && f.output_stream == f.streams[0] && length(f.destinations) == 1 && contains(f.destinations, "workspace")
    ])
    error_message = "Rows go unchanged to their own table."
  }
}

run "rejects_non_custom_streams" {
  command = plan

  variables {
    tables = { edge = { name = "AiplatEdge_CL", stream = "Microsoft-Edge", columns = [{ name = "TimeGenerated", type = "datetime" }] } }
  }

  expect_failures = [var.tables]
}
