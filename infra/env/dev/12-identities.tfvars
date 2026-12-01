# Where mcp-gateway (and the stage 14 stand-in) runs on AKS.
mcp_gateway_namespace       = "mcp-gateway"
mcp_gateway_service_account = "mcp-gateway"

# Shortest retention and an unlocked policy, so DEV evidence can be cleaned up.
# Production keeps the defaults: 365 days, locked.
evidence_retention_days = 1
evidence_policy_locked  = false
