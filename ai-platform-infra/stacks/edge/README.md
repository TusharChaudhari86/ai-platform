# edge stack

Public entrance for the Claude Enterprise custom connector, one per zone (plan D9, §9.5), applied by `environments/<zone>/edge`.

- `origin_mode = "apim"` (APIM v2 tier): Front Door links privately to the APIM gateway.
- `origin_mode = "application_gateway"` (classic tier in internal VNet mode): Front Door links privately to an internal Application Gateway that the edge team provides in front of APIM.

The choice comes from gate G1. The APIM or gateway owner approves the private connection after the first apply. Route patterns list only MCP paths; DNS records use the outputs.
