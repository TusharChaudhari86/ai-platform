variable "zone" {
  description = "Trust zone this bootstrap serves: nonprod or prod."
  type        = string

  validation {
    condition     = contains(["nonprod", "prod"], var.zone)
    error_message = "zone must be nonprod or prod."
  }
}

variable "environments" {
  description = "Environments hosted in this zone. nonprod hosts dev and uat; prod hosts prod."
  type        = list(string)

  validation {
    condition = (
      var.zone == "prod" ? toset(var.environments) == toset(["prod"]) :
      length(var.environments) > 0 && alltrue([for env in var.environments : contains(["dev", "uat"], env)])
    )
    error_message = "nonprod may host only dev and uat; prod hosts exactly prod."
  }
}

variable "tenant_id" {
  description = "Entra tenant ID."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.tenant_id))
    error_message = "tenant_id must be a lowercase GUID."
  }
}

variable "subscription_id" {
  description = "Subscription that holds this zone's platform resources."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.subscription_id))
    error_message = "subscription_id must be a lowercase GUID."
  }
}

variable "name_prefix" {
  description = "Short prefix in every resource name. Lowercase letters and digits."
  type        = string
  default     = "aiplat"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,9}$", var.name_prefix))
    error_message = "name_prefix must be 2 to 10 lowercase letters or digits, starting with a letter."
  }
}

variable "state_account_suffix" {
  description = "Suffix that makes the globally unique state account name, for example an organisation code."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,6}$", var.state_account_suffix))
    error_message = "state_account_suffix must be 2 to 6 lowercase letters or digits."
  }
}

variable "region_codes" {
  description = "Short codes used in names, by Azure location."
  type        = map(string)
  default = {
    eastus  = "eus"
    westus  = "wus"
    westus3 = "wus3"
  }
}

variable "primary_region" {
  description = "Location that holds the state account, the edge resource group and the zone-wide resources."
  type        = string

  validation {
    condition     = contains(keys(var.regions), var.primary_region)
    error_message = "primary_region must be one of the keys of regions."
  }
}

variable "regions" {
  description = "Operations network per Azure location. Production lists both regions; non-production lists one."
  type = map(object({
    address_space                 = list(string)
    agents_subnet_cidr            = string
    private_endpoints_subnet_cidr = string
    dns_servers                   = optional(list(string), [])
    hub_vnet_id                   = optional(string)
    use_remote_gateways           = optional(bool, false)
    egress_next_hop_ip            = string
    operator_cidrs                = optional(list(string), [])
    zones                         = optional(list(string), [])
    blob_private_dns_zone_id      = optional(string)
  }))

  validation {
    condition     = length(var.regions) > 0 && alltrue([for location in keys(var.regions) : contains(keys(var.region_codes), location)])
    error_message = "Every region key must be an Azure location listed in region_codes."
  }
}

variable "agents" {
  description = "Agent pool settings. Plan jobs and apply jobs run on separate pools."
  type = object({
    sku                        = optional(string, "Standard_D2s_v5")
    admin_username             = optional(string, "azureadmin")
    admin_ssh_public_key       = string
    plan_instances             = optional(number, 1)
    apply_instances            = optional(number, 1)
    encryption_at_host_enabled = optional(bool, true)
    source_image_id            = optional(string)
    terraform_version          = string
  })
}

variable "state" {
  description = "State account protection settings."
  type = object({
    replication_type = optional(string, "GZRS")
    retention_days   = optional(number, 30)
  })
  default = {}

  validation {
    condition     = contains(["GRS", "GZRS", "RAGRS", "RAGZRS"], var.state.replication_type)
    error_message = "State storage must be geo-redundant: GRS, GZRS, RAGRS or RAGZRS."
  }

  validation {
    condition     = var.state.retention_days >= 7 && var.state.retention_days <= 365
    error_message = "retention_days must be between 7 and 365."
  }
}

variable "bootstrap_admin_group_object_id" {
  description = "Entra group, ideally PIM-eligible, whose members may apply bootstrap and read or write its state."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.bootstrap_admin_group_object_id))
    error_message = "bootstrap_admin_group_object_id must be a lowercase GUID."
  }
}

variable "delegable_roles" {
  description = "Built-in roles apply-infra may assign, per resource group purpose, and only to service principals. Kept per purpose so that impersonation-capable roles stay where only platform-owned identities live. ARO names follow Microsoft's table for OpenShift 4.19."
  type = object({
    landing = list(string)
    cluster = list(string)
    core    = list(string)
  })
  default = {
    # Spoke VNet, subnets and route table: ARO operators and the resource provider.
    landing = [
      "Azure Red Hat OpenShift Cloud Controller Manager",
      "Azure Red Hat OpenShift Cluster Ingress Operator",
      "Azure Red Hat OpenShift File Storage Operator",
      "Azure Red Hat OpenShift Image Registry Operator",
      "Azure Red Hat OpenShift Machine API Operator",
      "Azure Red Hat OpenShift Network Operator",
      "Azure Red Hat OpenShift Service Operator",
      "Network Contributor",
    ]
    # Only ARO's own identities live here; Federated Credential lets the cluster
    # identity federate them and must never be grantable on other groups.
    cluster = [
      "Azure Red Hat OpenShift Federated Credential",
    ]
    # Environment services: data-plane roles for APIM, Capture and workloads.
    core = [
      "Azure Event Hubs Data Sender",
      "Cognitive Services OpenAI User",
      "Key Vault Secrets User",
      "Storage Blob Data Contributor",
    ]
  }
}

variable "compliance_group_object_id" {
  description = "Entra group that sets and clears legal holds on evidence containers."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$", var.compliance_group_object_id))
    error_message = "compliance_group_object_id must be a lowercase GUID."
  }
}

variable "grant_graph_permissions" {
  description = "Grant Microsoft Graph application permissions to pipeline identities. Needs a Privileged Role Administrator; otherwise the identity team applies the list in the graph_grants_required output."
  type        = bool
  default     = false
}

variable "log_analytics_workspace_id" {
  description = "Workspace for state access logs. Null until the landing root or the SOC provides one."
  type        = string
  default     = null
}

variable "enable_delete_locks" {
  description = "Put a delete lock on the state account."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags on every resource. owner, env, data-class and cost-centre are required."
  type        = map(string)

  validation {
    condition     = alltrue([for key in ["owner", "env", "data-class", "cost-centre"] : contains(keys(var.tags), key)])
    error_message = "tags must include owner, env, data-class and cost-centre."
  }
}
