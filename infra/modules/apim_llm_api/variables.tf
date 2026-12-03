variable "api_management_name" {
  description = "APIM instance the API is published on."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group of the APIM instance."
  type        = string
}

variable "environment" {
  description = "Environment name, shown in the API's display name."
  type        = string
}

variable "tenant_id" {
  description = "Entra tenant whose tokens are accepted."
  type        = string
}

variable "audience_client_id" {
  description = "Client ID of the platform API; accepted token audience."
  type        = string
}

variable "audience_uri" {
  description = "Identifier URI of the platform API; accepted token audience."
  type        = string
}

variable "kill_switch" {
  description = "Names of the kill-switch named values (from the apim_kill_switch module)."
  type = object({
    global    = string
    blocklist = string
  })
}

variable "path" {
  description = "URL path of the API on the gateway."
  type        = string
  default     = "ai/llm"
}

variable "backend_url" {
  description = "Azure OpenAI base URL, for example https://<account>.openai.azure.com/openai."
  type        = string

  validation {
    condition     = can(regex("^https://", var.backend_url))
    error_message = "backend_url must start with https://."
  }
}

variable "event_hubs_namespace_name" {
  description = "Event Hubs namespace that receives audit records."
  type        = string
}

variable "event_hub_name" {
  description = "Event hub that receives LLM audit records."
  type        = string
}

variable "tokens_per_minute" {
  description = "Tokens per minute each caller (user or app) may use."
  type        = number
  default     = 10000

  validation {
    condition     = var.tokens_per_minute >= 100
    error_message = "tokens_per_minute must be at least 100."
  }
}

variable "model_group_ids" {
  description = "For each model deployment, the access groups whose members may call it. A user token needs one of them in its groups claim; app tokens need the role LLM.Invoke.<model> (D25)."
  type        = map(list(string))
  default     = {}

  validation {
    condition = alltrue([
      for model, ids in var.model_group_ids :
      can(regex("^[A-Za-z0-9._-]{1,64}$", model)) && alltrue([for id in ids : can(regex("^[0-9a-f-]{36}$", id))])
    ])
    error_message = "Model names are letters, digits, dot, underscore and hyphen; group IDs are GUIDs."
  }
}

variable "gateway" {
  description = <<-EOT
    Send LLM calls to the governance gateway, mcp-gateway (plan D26), instead of
    calling Azure OpenAI directly. APIM exchanges the caller's token for a
    server token, as on the MCP path:
    url: the gateway's LLM base inside the VNet, for example http://10.20.0.251/llm/openai;
    forwarder_client_id: the platform API, whose federated credential trusts APIM's identity;
    identity_client_id: APIM's user-assigned identity that signs the exchange;
    gateway_identifier_uri: the mcp-gateway API server tokens are issued for.
    null: APIM calls backend_url (Azure OpenAI) with its own managed identity.
  EOT
  type = object({
    url                    = string
    forwarder_client_id    = string
    identity_client_id     = string
    gateway_identifier_uri = string
  })
  default = null

  validation {
    condition = var.gateway == null || (
      can(regex("^https?://", var.gateway.url)) &&
      can(regex("^[0-9a-f-]{36}$", var.gateway.forwarder_client_id)) &&
      can(regex("^[0-9a-f-]{36}$", var.gateway.identity_client_id)) &&
      can(regex("^api://[a-z0-9-]+$", var.gateway.gateway_identifier_uri))
    )
    error_message = "gateway.url must be http(s); client IDs must be GUIDs; gateway_identifier_uri must look like api://<lowercase-name>."
  }
}

variable "token_trace" {
  description = "DEV only: replies carry the identity proof APIM signed for the token exchange (header and payload, no signature) in x-gov-apim-assertion, and x-gov-apim-exchange = new or cached. Never in production."
  type        = bool
  default     = false
}
