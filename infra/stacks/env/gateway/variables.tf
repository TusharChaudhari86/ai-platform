# Values in environments/<env>/gateway.tfvars.

variable "mcp_gateway_url" {
  description = "Base URL of the governance gateway, mcp-gateway, inside the VNet (its internal load balancer), for example http://10.20.0.251. The address is reserved here; the reconciler routes APIM to it and the Helm chart binds the load balancer to it. null: no gateway, APIM calls Azure OpenAI itself."
  type        = string
  default     = null

  validation {
    condition     = var.mcp_gateway_url == null || can(regex("^https?://[^/]+$", var.mcp_gateway_url))
    error_message = "mcp_gateway_url is a scheme and host, without a path, for example http://10.20.0.251."
  }
}
