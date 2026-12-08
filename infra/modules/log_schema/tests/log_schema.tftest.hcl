variables {
  table_names = {
    edge          = "AiplatEdge_CL"
    gateway       = "AiplatGateway_CL"
    evidence      = "AiplatEvidence_CL"
    access_change = "AiplatAccessChange_CL"
    pipeline      = "AiplatPipeline_CL"
  }
}

run "every_table_has_time_and_unique_columns" {
  command = plan

  assert {
    condition = alltrue([
      for t in values(output.tables) :
      contains([for c in t.columns : c.name], "TimeGenerated") && length(distinct([for c in t.columns : c.name])) == length(t.columns)
    ])
    error_message = "Every table needs TimeGenerated and no column twice."
  }

  assert {
    condition     = output.tables.edge.stream == "Custom-AiplatEdge_CL"
    error_message = "Streams are Custom-<table>."
  }

  assert {
    condition = alltrue(flatten([
      for t in values(output.tables) : [for c in t.columns : contains(["string", "int", "long", "real", "boolean", "datetime", "dynamic"], c.type)]
    ]))
    error_message = "Only types both tables and DCR streams accept."
  }

  # Log Analytics drops these silently from custom tables, which then
  # makes the data collection rule invalid.
  assert {
    condition = alltrue(flatten([
      for t in values(output.tables) : [for c in t.columns : !contains(["TenantId", "Type", "SourceSystem", "MG", "ManagementGroupName", "Computer", "RawData", "_ResourceId", "_SubscriptionId", "_BilledSize", "_IsBillable", "_ItemId", "_TimeReceived"], c.name)]
    ]))
    error_message = "A column uses a name Log Analytics reserves."
  }
}

run "token_columns_are_on_edge_and_gateway" {
  command = plan

  assert {
    condition = alltrue([
      for key in ["edge", "gateway"] :
      length(setsubtract(["PromptTokens", "CachedTokens", "CompletionTokens", "ReasoningTokens", "TotalTokens", "Model"], [for c in output.tables[key].columns : c.name])) == 0
    ])
    error_message = "Token usage columns are missing."
  }
}

run "access_changes_record_what_the_admin_ui_changed" {
  command = plan

  assert {
    condition     = length(setsubtract(["Producer", "TargetType", "TargetId", "RequestId", "ApproverOid", "GroupName", "MemberOid", "OperatorOid"], [for c in output.tables.access_change.columns : c.name])) == 0
    error_message = "access_change needs the producer, the target, the request and the approver as well as the membership columns."
  }
}

run "rejects_names_without_cl" {
  command = plan

  variables {
    table_names = {
      edge          = "AiplatEdge"
      gateway       = "AiplatGateway_CL"
      evidence      = "AiplatEvidence_CL"
      access_change = "AiplatAccessChange_CL"
      pipeline      = "AiplatPipeline_CL"
    }
  }

  expect_failures = [var.table_names]
}
