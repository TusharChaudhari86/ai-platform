# The DEV model deployment allows 1,000 tokens per minute in total, so one
# caller may use all of it.
llm_tokens_per_minute = 1000

# MCP calls per caller (app and user) per minute; above it APIM answers 429
# before asking Entra for a server token.
mcp_calls_per_minute = 60

# Stand-in for mcp-gateway until it exists: an echo server on AKS behind an
# internal load balancer at a fixed address in snet-aks-system
# (stacks/env/gateway/k8s/echo-stub.yaml, deployed with deploy-stub.sh).
mcp_servers = {
  echo = {
    backend_url = "http://10.20.0.250"
  }
  # Internal MCP server behind the governance gateway (repository mcp-gateway).
  platform-tools = {}
}

# The governance gateway, mcp-gateway (plan D26): an internal load balancer in
# snet-aks-system, next to the stand-in. LLM calls and platform-tools go through it.
mcp_gateway_url = "http://10.20.0.251"

# DEV only: show every token in the flow (no signatures) for the sandbox UI.
token_trace = true

# Edge events (logging plan L6, section 12 item 2): user principal name and
# client IP are recorded in DEV, where every user is a test account.
log_user_upn  = true
log_client_ip = true
