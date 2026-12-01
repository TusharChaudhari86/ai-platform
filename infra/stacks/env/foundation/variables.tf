# Values in environments/<env>/foundation.tfvars.

variable "vnet_address_space" {
  description = "VNet range, /16 to /22. Split into four equal subnets: AKS system, AKS user, private endpoints, APIM. Must not overlap the AKS pod and service ranges (192.168.0.0/16, 172.16.0.0/16)."
  type        = string

  validation {
    condition = (
      can(cidrnetmask(var.vnet_address_space)) &&
      tonumber(try(split("/", var.vnet_address_space)[1], 0)) >= 16 &&
      tonumber(try(split("/", var.vnet_address_space)[1], 0)) <= 22 &&
      !can(regex("^(192\\.168\\.|172\\.16\\.)", var.vnet_address_space))
    )
    error_message = "vnet_address_space must be a /16 to /22 range outside 192.168.0.0/16 and 172.16.0.0/16, for example 10.20.0.0/22."
  }
}

variable "firewall_private_ip" {
  description = "Private IP of a hub firewall. When set, AKS subnets send all outbound traffic to it. When null, AKS uses its own load balancer for egress."
  type        = string
  default     = null
}

variable "app_insights_retention_days" {
  description = "Days App Insights keeps data."
  type        = number
  default     = 30
}

variable "app_insights_public_ingestion_enabled" {
  description = "Accept telemetry over the public endpoint. Needed until an Azure Monitor private link scope exists."
  type        = bool
  default     = false
}

variable "app_insights_public_query_enabled" {
  description = "Allow queries from the public endpoint."
  type        = bool
  default     = false
}
