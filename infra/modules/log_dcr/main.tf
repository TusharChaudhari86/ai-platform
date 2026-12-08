# A Direct data collection rule: log-ingest posts rows for each log table to
# the rule's own ingestion endpoint (no Data Collection Endpoint needed), and
# the rule writes them unchanged into the workspace's custom tables
# (logging plan L3). Only identities with Monitoring Metrics Publisher on the
# rule can post.
resource "azurerm_monitor_data_collection_rule" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  kind                = "Direct"
  description         = "AI platform logs: log-ingest to the custom tables."
  tags                = var.tags

  destinations {
    log_analytics {
      name                  = "workspace"
      workspace_resource_id = var.workspace_id
    }
  }

  dynamic "stream_declaration" {
    for_each = var.tables

    content {
      stream_name = stream_declaration.value.stream

      dynamic "column" {
        for_each = stream_declaration.value.columns

        content {
          name = column.value.name
          type = column.value.type
        }
      }
    }
  }

  dynamic "data_flow" {
    for_each = var.tables

    content {
      streams       = [data_flow.value.stream]
      destinations  = ["workspace"]
      transform_kql = "source"
      output_stream = "Custom-${data_flow.value.name}"
    }
  }
}
