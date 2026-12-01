# Values in environments/<env>/gateway.tfvars.

variable "llm_tokens_per_minute" {
  description = "Tokens per minute each caller (user or app) may use through APIM."
  type        = number
  default     = 10000
}

variable "mcp_servers" {
  description = "MCP servers published through APIM, by server name (/ai/mcp/<name>). backend_url is mcp-gateway's address for that server inside the VNet."
  type = map(object({
    backend_url = string
  }))
  default = {}
}

variable "mcp_calls_per_minute" {
  description = "MCP calls each caller (app and user) may make per minute through APIM."
  type        = number
  default     = 60
}
