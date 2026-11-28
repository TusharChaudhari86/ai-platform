# public_edge

Public entrance for the Claude Enterprise custom connector (plan D9, §9.5): one Front Door Premium profile per zone.

- Only MCP paths (`/<env>/ai/mcp/*`) are routed, HTTPS only, on a custom domain with a managed certificate. The default Front Door domain is not linked.
- Origins are reached only through Private Link. On an APIM v2 tier the target is APIM itself (`target_type = "Gateway"`); on a classic tier it is an internal Application Gateway supplied by the edge team, with `target_type` set to its frontend IP configuration name. The origin owner approves each private connection.
- WAF in prevention mode: a first custom rule blocks every connecting address (`SocketAddr`, not the spoofable `X-Forwarded-For`-based `RemoteAddr`) outside `allowed_source_cidrs` (Anthropic's published range, `160.79.104.0/21` at the time of the M0 spike; confirm at G7), then the default and bot manager rule sets. Expect to tune exclusions for JSON-RPC bodies in DEV.
- A 240-second response timeout keeps streamed tool responses open.

DNS: create a CNAME from the custom domain to `endpoint_host_name` and a TXT record with `custom_domain_validation_token`, unless `dns_zone_id` points at an Azure DNS zone the edge identity may write.
