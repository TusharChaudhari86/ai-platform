# Values in environments/<env>/apim.tfvars.

variable "apim_sku_name" {
  description = "Tier and units. Developer_1 is the cheapest that can sit in a VNet (no SLA); Premium_N for production."
  type        = string
  default     = "Premium_1"
}

variable "apim_virtual_network_type" {
  description = "External: gateway reachable from the internet, backends reached through the VNet. Internal: gateway reachable only from the VNet."
  type        = string
  default     = "Internal"
}

variable "publisher_name" {
  description = "Organisation name shown by APIM."
  type        = string
}

variable "publisher_email" {
  description = "Address APIM sends system notifications to."
  type        = string
}

variable "diagnostic_log_categories" {
  description = "APIM log categories sent to the zone workspace."
  type        = list(string)
  default     = ["GatewayLogs"]
}

variable "alerts_enabled" {
  description = "Create this stack's metric alerts (they email the zone's action group)."
  type        = bool
  default     = true
}
