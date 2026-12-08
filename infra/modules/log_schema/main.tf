# The columns of the log tables (logging plan, section 5.2), in one place: the
# zone stack creates the tables from them and each environment's data
# collection rule declares its input streams from them, so the two cannot drift.
# No resources. Column types are the ones both tables and DCR streams accept.
locals {
  identity = [
    { name = "AppId", type = "string" },
    { name = "AppName", type = "string" },
    { name = "UserOid", type = "string" },
  ]
  tokens = [
    { name = "Model", type = "string" },
    { name = "PromptTokens", type = "long" },
    { name = "CachedTokens", type = "long" },
    { name = "CompletionTokens", type = "long" },
    { name = "ReasoningTokens", type = "long" },
    { name = "TotalTokens", type = "long" },
  ]
  event = [
    { name = "TimeGenerated", type = "datetime" },
    { name = "EventId", type = "string" },
    { name = "CorrelationId", type = "string" },
    { name = "Environment", type = "string" },
  ]

  columns = {
    # One row per APIM request: authentication, token exchange, authorization, usage.
    edge = concat(local.event, [
      { name = "Api", type = "string" },
      { name = "Operation", type = "string" },
      { name = "Server", type = "string" },
      { name = "Method", type = "string" },
      { name = "Status", type = "int" },
      { name = "DurationMs", type = "long" },
      { name = "ClientIp", type = "string" },
      { name = "AuthOutcome", type = "string" },
      { name = "AuthFailureReason", type = "string" },
      { name = "TokenKind", type = "string" },
      { name = "EntraTenantId", type = "string" },
      ], local.identity, [
      { name = "AppOwner", type = "string" },
      { name = "UserUpn", type = "string" },
      { name = "ExchangeMode", type = "string" },
      { name = "ExchangeOutcome", type = "string" },
      { name = "EntraErrorCode", type = "string" },
      { name = "AuthzDecision", type = "string" },
      { name = "AuthzRule", type = "string" },
      { name = "ResourceType", type = "string" },
      { name = "Resource", type = "string" },
      ], local.tokens, [
      { name = "Stream", type = "boolean" },
      { name = "UsageSource", type = "string" },
      { name = "RemainingTokens", type = "long" },
    ])

    # One row per mcp-gateway call: what each step decided.
    gateway = concat(local.event, [
      { name = "Api", type = "string" },
      { name = "Target", type = "string" },
      { name = "McpMethod", type = "string" },
      { name = "Tool", type = "string" },
      { name = "ToolClass", type = "string" },
      { name = "CallerKind", type = "string" },
      ], local.identity, [
      { name = "Outcome", type = "string" },
      { name = "DenyStep", type = "string" },
      { name = "DenyStatus", type = "int" },
      { name = "Steps", type = "dynamic" },
      { name = "PolicyFindings", type = "dynamic" },
      { name = "Redactions", type = "int" },
      { name = "UpstreamStatus", type = "int" },
      ], local.tokens, [
      { name = "DurationMs", type = "long" },
      { name = "CaptureTo", type = "string" },
    ])

    # One row per evidence blob: where it is and its hash, never its content.
    evidence = concat(local.event, [
      { name = "Api", type = "string" },
      { name = "Target", type = "string" },
      { name = "Phase", type = "string" },
      { name = "AppId", type = "string" },
      { name = "UserOid", type = "string" },
      { name = "Status", type = "int" },
      { name = "BlobName", type = "string" },
      { name = "Sha256", type = "string" },
      { name = "Bytes", type = "long" },
      { name = "ViaOutbox", type = "boolean" },
    ])

    # One row per access change: group membership (grant_access.py) or any
    # Entra/APIM change the admin UI's reconciler applies (TargetType set).
    access_change = concat(local.event, [
      { name = "Producer", type = "string" },
      { name = "Action", type = "string" },
      { name = "GroupName", type = "string" },
      { name = "GroupId", type = "string" },
      { name = "MemberOid", type = "string" },
      { name = "MemberUpn", type = "string" },
      { name = "OperatorOid", type = "string" },
      { name = "Reason", type = "string" },
      { name = "Result", type = "string" },
      { name = "TargetType", type = "string" },
      { name = "TargetId", type = "string" },
      { name = "RequestId", type = "string" },
      { name = "ApproverOid", type = "string" },
    ])

    # The consumer's own health, one row per hub and partition per minute.
    pipeline = [
      { name = "TimeGenerated", type = "datetime" },
      { name = "Environment", type = "string" },
      { name = "Instance", type = "string" },
      { name = "Hub", type = "string" },
      { name = "Partition", type = "string" },
      { name = "EventsRead", type = "long" },
      { name = "EvidenceWritten", type = "long" },
      { name = "EventsIngested", type = "long" },
      { name = "EventsQuarantined", type = "long" },
      { name = "OutboxReplayed", type = "long" },
      { name = "LagSeconds", type = "long" },
      { name = "LastError", type = "string" },
    ]
  }
}
