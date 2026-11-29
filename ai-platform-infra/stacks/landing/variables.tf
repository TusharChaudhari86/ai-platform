variable "zone" {
  description = "nonprod or prod."
  type        = string
}

variable "location" {
  description = "Azure location of this regional apply."
  type        = string
}

variable "unique_suffix" {
  description = "Suffix for globally unique names."
  type        = string
}

variable "network" {
  description = "Spoke layout; see modules/network_spoke."
  type = object({
    address_space                 = list(string)
    aks_system_subnet_cidr        = string
    aks_user_subnet_cidr          = string
    private_endpoints_subnet_cidr = string
    dns_servers                   = optional(list(string), [])
    hub_vnet_id                   = optional(string)
    use_remote_gateways           = optional(bool, false)
    egress_next_hop_ip            = string
  })
}

variable "registry" {
  description = "create in the zone's primary region; replica elsewhere (geo-replicated, reached through a local private endpoint)."
  type = object({
    mode                      = string
    primary_location          = string
    geo_replication_locations = optional(list(string), [])
    zone_redundancy_enabled   = optional(bool, true)
    private_dns_zone_id       = optional(string)
  })

  validation {
    condition     = contains(["create", "replica"], var.registry.mode)
    error_message = "registry.mode must be create or replica."
  }
}

variable "log_analytics" {
  description = "create a workspace, or reference one the SOC provides."
  type = object({
    mode           = optional(string, "create")
    workspace_id   = optional(string)
    retention_days = optional(number, 90)
  })
  default = {}

  validation {
    condition     = contains(["create", "reference"], var.log_analytics.mode) && (var.log_analytics.mode == "create" || var.log_analytics.workspace_id != null)
    error_message = "log_analytics.mode must be create, or reference with a workspace_id."
  }
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
