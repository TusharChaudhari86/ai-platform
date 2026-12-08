# The governance gateway, mcp-gateway (plan D26): an internal load balancer in
# snet-aks-system. LLM calls and gateway-backed MCP servers go through it.
# Rate limits, token trace, edge-event fields and the MCP servers themselves
# are APIM configuration, owned by the admin UI (admin-ui/config/dev/).
mcp_gateway_url = "http://10.20.0.251"
