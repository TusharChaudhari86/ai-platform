# The usage workbook (logging plan section 7): one tab per question, every
# query on the KQL functions (L10), never on the tables.
locals {
  # Environment filter for any function result.
  env = "| where '*' in ({Environment}) or Environment in ({Environment})"
  app = "iff(isnotempty(AppName), AppName, AppId)"
  usr = "iff(isnotempty(UserUpn), UserUpn, UserOid)"

  tabs = {
    overview = "Overview"
    tokens   = "Token usage"
    authn    = "Authentication"
    authz    = "Authorization"
    mcp      = "MCP usage"
    evidence = "Evidence"
    access   = "Access changes"
    health   = "Pipeline health"
  }

  # Headline numbers: rows of (Metric, Value) in display order, shown as tiles.
  tiles = {
    overview = { fn = "AiplatRequests()", metrics = [
      ["Requests", "count()"], ["Errors (4xx, 5xx)", "countif(Status >= 400)"], ["Denied", "countif(AuthzDecision == 'deny')"],
      ["Authentication failures", "countif(AuthOutcome == 'failure')"], ["Tokens", "sum(TotalTokens)"],
      ["Users", "dcountif(UserOid, isnotempty(UserOid))"], ["Apps", "dcountif(AppId, isnotempty(AppId))"],
    ] }
    tokens = { fn = "AiplatTokenUsage()", metrics = [
      ["LLM calls", "count()"], ["Prompt tokens", "sum(PromptTokens)"], ["Cached prompt tokens", "sum(CachedTokens)"],
      ["Completion tokens", "sum(CompletionTokens)"], ["Reasoning tokens", "sum(ReasoningTokens)"], ["Total tokens", "sum(TotalTokens)"],
      ["Estimated cost (USD)", "round(sum(CostUsd), 4)"], ["Calls without usage", "countif(Status < 400 and UsageSource != 'response')"],
    ] }
    authn = { fn = "AiplatAuthentication()", metrics = [
      ["Failures", "countif(AuthOutcome == 'failure')"], ["Token exchange failures", "countif(ExchangeOutcome == 'failure')"],
      ["Failing client IPs", "dcountif(ClientIp, AuthOutcome == 'failure' and isnotempty(ClientIp))"],
    ] }
    authz = { fn = "AiplatAuthorization()", metrics = [
      ["Allowed", "countif(Decision == 'allow')"], ["Denied", "countif(Decision == 'deny')"],
      ["Denied at APIM", "countif(Decision == 'deny' and EnforcementPoint == 'apim')"],
      ["Denied at gateway", "countif(Decision == 'deny' and EnforcementPoint == 'gateway')"],
    ] }
    evidence = { fn = "AiplatEvidence()", metrics = [
      ["Gateway calls", "count()"], ["Complete evidence", "countif(Complete)"], ["Incomplete", "countif(not(Complete))"],
      ["Via outbox", "countif(ViaOutbox == 1)"], ["Evidence MB", "round(sum(EvidenceBytes) / 1048576.0, 2)"],
    ] }
  }

  tile_queries = {
    for tab, t in local.tiles : tab => join("\n", concat(
      ["let r = ${t.fn} ${local.env};", "union"],
      [for i, m in t.metrics : "  (r | summarize Value = todouble(${m[1]}) | extend Metric = '${m[0]}', Order = ${i})${i < length(t.metrics) - 1 ? "," : ""}"],
      ["| order by Order asc | project Metric, Value"]
    ))
  }

  charts = [
    # Overview
    { tab = "overview", title = "Requests by API", viz = "timechart", width = "50", query = "AiplatRequests() ${local.env} | summarize Requests = count() by bin(TimeGenerated, {TimeRange:grain}), Api" },
    { tab = "overview", title = "Requests by status", viz = "barchart", width = "50", query = "AiplatRequests() ${local.env} | summarize Requests = count() by Status = tostring(Status) | order by Status asc" },
    { tab = "overview", title = "Top apps", viz = "table", width = "50", query = "AiplatRequests() ${local.env} | summarize Requests = count(), Denied = countif(AuthzDecision == 'deny'), Tokens = sum(TotalTokens) by App = ${local.app} | top 10 by Requests" },
    { tab = "overview", title = "Top users", viz = "table", width = "50", query = "AiplatRequests() ${local.env} | where TokenKind == 'user' | summarize Requests = count(), Denied = countif(AuthzDecision == 'deny'), Tokens = sum(TotalTokens) by User = ${local.usr} | top 10 by Requests" },
    # Token usage
    { tab = "tokens", title = "Tokens by model", viz = "timechart", width = "50", query = "AiplatTokenUsage() ${local.env} | summarize Tokens = sum(TotalTokens) by bin(TimeGenerated, {TimeRange:grain}), Model" },
    { tab = "tokens", title = "Tokens by app", viz = "barchart", width = "50", query = "AiplatTokenUsage() ${local.env} | summarize Tokens = sum(TotalTokens) by App = ${local.app} | top 10 by Tokens" },
    { tab = "tokens", title = "Usage by app, user and model", viz = "table", width = "100", query = "AiplatTokenUsage() ${local.env} | summarize Calls = count(), Prompt = sum(PromptTokens), Cached = sum(CachedTokens), Completion = sum(CompletionTokens), Reasoning = sum(ReasoningTokens), Total = sum(TotalTokens), CostUsd = round(sum(CostUsd), 4) by App = ${local.app}, User = ${local.usr}, Model | order by Total desc" },
    { tab = "tokens", title = "Tokens per day", viz = "table", width = "50", query = "AiplatTokenUsage() ${local.env} | summarize Prompt = sum(PromptTokens), Completion = sum(CompletionTokens), Total = sum(TotalTokens) by Day = startofday(TimeGenerated) | order by Day desc" },
    { tab = "tokens", title = "Throttled by token or rate limit (429)", viz = "table", width = "50", query = "AiplatTokenUsage() ${local.env} | where Status == 429 | summarize Throttled = count() by App = ${local.app}, User = ${local.usr}, Rule = AuthzRule | order by Throttled desc" },
    # Authentication
    { tab = "authn", title = "Failures by reason", viz = "barchart", width = "50", query = "AiplatAuthentication() ${local.env} | where AuthOutcome == 'failure' | summarize Failures = count() by Reason = strcat(EnforcementPoint, ': ', AuthFailureReason) | order by Failures desc" },
    { tab = "authn", title = "Failures over time", viz = "timechart", width = "50", query = "AiplatAuthentication() ${local.env} | where AuthOutcome == 'failure' | summarize Failures = count() by bin(TimeGenerated, {TimeRange:grain}), AuthFailureReason" },
    { tab = "authn", title = "Token exchange failures (Entra error code)", viz = "table", width = "50", query = "AiplatAuthentication() ${local.env} | where ExchangeOutcome == 'failure' | summarize Failures = count(), Last = max(TimeGenerated) by EntraErrorCode, App = ${local.app}, User = ${local.usr} | order by Failures desc" },
    { tab = "authn", title = "Failures by client IP", viz = "table", width = "50", query = "AiplatAuthentication() ${local.env} | where AuthOutcome == 'failure' | summarize Failures = count(), Reasons = make_set(AuthFailureReason), Last = max(TimeGenerated) by ClientIp | order by Failures desc" },
    { tab = "authn", title = "Recent failures", viz = "table", width = "100", query = "AiplatAuthentication() ${local.env} | where AuthOutcome == 'failure' or ExchangeOutcome == 'failure' | top 50 by TimeGenerated desc | project TimeGenerated, EnforcementPoint, Api, Server, Status, AuthFailureReason, ExchangeOutcome, EntraErrorCode, App = ${local.app}, User = ${local.usr}, ClientIp, CorrelationId" },
    # Authorization
    { tab = "authz", title = "Denials by rule", viz = "barchart", width = "50", query = "AiplatAuthorization() ${local.env} | where Decision == 'deny' | summarize Denials = count() by Rule = strcat(EnforcementPoint, ': ', Rule) | order by Denials desc" },
    { tab = "authz", title = "Denials over time", viz = "timechart", width = "50", query = "AiplatAuthorization() ${local.env} | where Decision == 'deny' | summarize Denials = count() by bin(TimeGenerated, {TimeRange:grain}), Rule" },
    { tab = "authz", title = "Who asked for what they lack", viz = "table", width = "100", query = "AiplatAuthorization() ${local.env} | where Decision == 'deny' | summarize Denials = count(), Last = max(TimeGenerated) by EnforcementPoint, Rule, ResourceType, Resource, Tool, App = ${local.app}, User = ${local.usr} | order by Denials desc" },
    # MCP usage
    { tab = "mcp", title = "Tool calls by server and tool", viz = "barchart", width = "50", query = "AiplatMcpUsage() ${local.env} | where McpMethod == 'tools/call' | summarize Calls = count() by Tool = strcat(Server, ' / ', Tool) | top 15 by Calls" },
    { tab = "mcp", title = "Tool calls by class", viz = "barchart", width = "50", query = "AiplatMcpUsage() ${local.env} | where McpMethod == 'tools/call' | summarize Calls = count() by ToolClass" },
    { tab = "mcp", title = "Policy outcomes per tool", viz = "table", width = "50", query = "AiplatMcpUsage() ${local.env} | where McpMethod == 'tools/call' | summarize Calls = count(), Denied = countif(GatewayOutcome == 'deny'), Redactions = sum(Redactions), Findings = make_bag(PolicyFindings) by Server, Tool, ToolClass | order by Calls desc" },
    { tab = "mcp", title = "Latency per server (ms)", viz = "table", width = "50", query = "AiplatMcpUsage() ${local.env} | summarize Requests = count(), P50 = percentile(DurationMs, 50), P95 = percentile(DurationMs, 95) by Server, McpMethod | order by Requests desc" },
    # Evidence
    { tab = "evidence", title = "Calls with incomplete evidence", viz = "table", width = "100", query = "AiplatEvidence() ${local.env} | where not(Complete) | top 100 by TimeGenerated desc | project TimeGenerated, CorrelationId, Api, Target, Tool, Outcome, DenyStep, Phases, Blobs" },
    { tab = "evidence", title = "Recent evidence", viz = "table", width = "100", query = "AiplatEvidence() ${local.env} | where Complete | top 100 by TimeGenerated desc | project TimeGenerated, CorrelationId, Api, Target, Tool, Phases, Blobs, EvidenceBytes, ViaOutbox" },
    # Access changes
    { tab = "access", title = "Access changes", viz = "table", width = "100", query = "AiplatAccessChanges() | where Environment == '' or '*' in ({Environment}) or Environment in ({Environment}) | order by TimeGenerated desc" },
    # Pipeline health
    { tab = "health", title = "Consumer lag (seconds)", viz = "timechart", width = "50", query = "AiplatPipelineHealth() ${local.env} | summarize MaxLagSeconds = max(MaxLagSeconds) by TimeGenerated, Hub" },
    { tab = "health", title = "Events handled", viz = "timechart", width = "50", query = "AiplatPipelineHealth() ${local.env} | summarize Read = sum(Read), Ingested = sum(Ingested), EvidenceWritten = sum(EvidenceWritten), Quarantined = sum(Quarantined), OutboxReplayed = sum(OutboxReplayed) by TimeGenerated" },
    { tab = "health", title = "APIM requests without an edge event (older than 10 minutes)", viz = "table", width = "50", query = "AiplatReconciliation() | where TimeGenerated < ago(10m) | summarize Missing = count(), Example = take_any(CorrelationId) by ApiId" },
    { tab = "health", title = "Daily cap and ingestion problems", viz = "table", width = "50", query = "_LogOperation | where Category in ('Ingestion', 'Data collection') or Operation has 'quota' | project TimeGenerated, Category, Operation, Level, Detail | top 50 by TimeGenerated desc" },
    { tab = "health", title = "Volume of AI platform tables (MB)", viz = "barchart", width = "50", query = "Usage | where DataType startswith 'Aiplat' | summarize MB = round(sum(Quantity), 3) by DataType" },
    { tab = "health", title = "Last consumer errors", viz = "table", width = "50", query = "AiplatPipelineHealth() ${local.env} | where isnotempty(LastError) | top 20 by TimeGenerated desc | project TimeGenerated, Hub, LastError" },
  ]

  query_defaults = {
    version                  = "KqlItem/1.0"
    timeContextFromParameter = "TimeRange"
    timeContext              = { durationMs = 0 }
    queryType                = 0
    resourceType             = "microsoft.operationalinsights/workspaces"
    crossComponentResources  = [lower(var.workspace_id)]
    size                     = 0
  }

  workbook = {
    version             = "Notebook/1.0"
    fallbackResourceIds = [lower(var.workspace_id)]
    "$schema"           = "https://github.com/Microsoft/Application-Insights-Workbooks/blob/master/schema/workbook.json"
    items = concat(
      [
        {
          type    = 1
          name    = "intro"
          content = { json = "## AI platform usage\nAuthentication, authorization, token usage, MCP usage and evidence, from APIM, mcp-gateway and log-ingest. Every query reads the `Aiplat*()` functions (logging plan L10)." }
        },
        {
          type = 9
          name = "parameters"
          content = {
            version = "KqlParameterItem/1.0"
            parameters = [
              {
                id           = "time", name = "TimeRange", label = "Time range", type = 4, isRequired = true
                value        = { durationMs = 86400000 }
                typeSettings = { selectableValues = [for ms in [3600000, 14400000, 86400000, 604800000, 2592000000] : { durationMs = ms }], allowCustom = true }
              },
              {
                id                      = "env", name = "Environment", type = 2, multiSelect = true, quote = "'", delimiter = ","
                query                   = "AiplatEdge_CL | distinct Environment | order by Environment asc"
                typeSettings            = { additionalResourceOptions = ["value::all"], selectAllValue = "*", showDefault = false }
                defaultValue            = "value::all"
                timeContext             = { durationMs = 2592000000 }
                queryType               = 0
                resourceType            = "microsoft.operationalinsights/workspaces"
                crossComponentResources = [lower(var.workspace_id)]
              },
            ]
          }
        },
        {
          type = 11
          name = "tabs"
          content = {
            version = "LinkItem/1.0"
            style   = "tabs"
            links = [for key, label in local.tabs : {
              id = key, cellValue = "Tab", linkTarget = "parameter", linkLabel = label, subTarget = key, style = "link"
            }]
          }
        },
      ],
      [for tab, query in local.tile_queries : {
        type = 3
        name = "${tab}-tiles"
        content = merge(local.query_defaults, {
          query         = query
          size          = 4
          visualization = "tiles"
          tileSettings = {
            titleContent = { columnMatch = "Metric", formatter = 1 }
            leftContent  = { columnMatch = "Value", formatter = 12, formatOptions = { palette = "auto" }, numberFormat = { unit = 17, options = { maximumSignificantDigits = 4 } } }
            showBorder   = false
          }
        })
        conditionalVisibility = { parameterName = "Tab", comparison = "isEqualTo", value = tab }
      }],
      [for i, c in local.charts : {
        type                  = 3
        name                  = "${c.tab}-${i}"
        content               = merge(local.query_defaults, { query = c.query, title = c.title, visualization = c.viz })
        customWidth           = c.width
        conditionalVisibility = { parameterName = "Tab", comparison = "isEqualTo", value = c.tab }
      }],
    )
  }
}
