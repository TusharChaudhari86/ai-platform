# Values in environments/<env>/gateway.tfvars.

variable "llm_tokens_per_minute" {
  description = "Tokens per minute each caller (user or app) may use through APIM."
  type        = number
  default     = 10000
}

variable "mcp_servers" {
  description = "MCP servers published through APIM, by server name (/ai/mcp/<name>). backend_url is where APIM sends that server's calls inside the VNet; null means mcp-gateway: <mcp_gateway_url>/mcp/<name>."
  type = map(object({
    backend_url = optional(string)
  }))
  default = {}

  validation {
    condition     = alltrue([for s in values(var.mcp_servers) : s.backend_url == null || can(regex("^https?://", s.backend_url))])
    error_message = "backend_url must be an http or https URL."
  }
}

variable "mcp_gateway_url" {
  description = "Base URL of the governance gateway, mcp-gateway, inside the VNet (its internal load balancer), for example http://10.20.0.251. Set: LLM calls and MCP servers without a backend_url go through it (plan D26). null: APIM calls Azure OpenAI itself."
  type        = string
  default     = null

  validation {
    condition     = var.mcp_gateway_url == null || can(regex("^https?://[^/]+$", var.mcp_gateway_url))
    error_message = "mcp_gateway_url is a scheme and host, without a path, for example http://10.20.0.251."
  }
}

variable "mcp_calls_per_minute" {
  description = "MCP calls each caller (app and user) may make per minute through APIM."
  type        = number
  default     = 60
}

variable "token_trace" {
  description = "DEV only: APIM replies carry the identity proof it signed for the token exchange (no signature) and whether the server token was new or cached, so a sandbox can show every token in the flow. Never in production."
  type        = bool
  default     = false
}

variable "log_user_upn" {
  description = "Put the user's principal name in edge events (personal data; logging plan L6)."
  type        = bool
  default     = false
}

variable "log_client_ip" {
  description = "Put the caller's IP address in edge events (personal data; logging plan L6)."
  type        = bool
  default     = false
}
