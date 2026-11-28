variable "name_prefix" {
  description = "Short prefix used in every resource name, for example aiplat."
  type        = string
}

variable "zone" {
  description = "Trust zone this region belongs to: nonprod or prod."
  type        = string

  validation {
    condition     = contains(["nonprod", "prod"], var.zone)
    error_message = "zone must be nonprod or prod."
  }
}

variable "location" {
  description = "Azure location, for example eastus."
  type        = string
}

variable "region_code" {
  description = "Short region code used in names, for example eus."
  type        = string
}

variable "resource_group_name" {
  description = "Existing operations resource group for this region."
  type        = string
}

variable "network" {
  description = "Operations VNet layout and hub connectivity for this region."
  type = object({
    address_space                 = list(string)
    agents_subnet_cidr            = string
    private_endpoints_subnet_cidr = string
    dns_servers                   = optional(list(string), [])
    hub_vnet_id                   = optional(string)
    use_remote_gateways           = optional(bool, false)
    egress_next_hop_ip            = string
    operator_cidrs                = optional(list(string), [])
  })

  validation {
    condition = alltrue([
      for cidr in concat(var.network.address_space, [var.network.agents_subnet_cidr, var.network.private_endpoints_subnet_cidr], var.network.operator_cidrs) :
      can(cidrhost(cidr, 0))
    ])
    error_message = "Every address range must be valid CIDR notation."
  }

  validation {
    condition     = can(cidrhost("${var.network.egress_next_hop_ip}/32", 0))
    error_message = "egress_next_hop_ip must be the IPv4 address of the approved firewall next hop."
  }
}

variable "state_account_id" {
  description = "Resource ID of the Terraform state storage account reached through a private endpoint in this region."
  type        = string
}

variable "blob_private_dns_zone_id" {
  description = "ID of the central privatelink.blob.core.windows.net zone. Null when DNS records are created by Azure Policy."
  type        = string
  default     = null
}

variable "pools" {
  description = "Agent pools in this region. Each pool carries only the identities its jobs may use."
  type = map(object({
    instances    = number
    identity_ids = list(string)
  }))

  validation {
    condition     = alltrue([for pool in values(var.pools) : length(pool.identity_ids) > 0 && pool.instances >= 0])
    error_message = "Every pool needs at least one identity and a non-negative instance count."
  }
}

variable "agent" {
  description = "Virtual machine settings shared by the agent pools."
  type = object({
    sku                        = optional(string, "Standard_D2s_v5")
    admin_username             = optional(string, "azureadmin")
    admin_ssh_public_key       = string
    zones                      = optional(list(string), [])
    encryption_at_host_enabled = optional(bool, true)
    source_image_id            = optional(string)
    image = optional(object({
      publisher = string
      offer     = string
      sku       = string
      version   = string
      }), {
      publisher = "Canonical"
      offer     = "ubuntu-24_04-lts"
      sku       = "server"
      version   = "latest"
    })
    terraform_version = string
    java_package      = optional(string, "openjdk-21-jre-headless")
  })

  validation {
    condition     = can(regex("^(ssh-(rsa|ed25519)|ecdsa-sha2-nistp(256|384|521)) ", var.agent.admin_ssh_public_key))
    error_message = "admin_ssh_public_key must be an OpenSSH public key."
  }

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.agent.terraform_version))
    error_message = "terraform_version must be an exact version such as 1.17.2."
  }
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
}
