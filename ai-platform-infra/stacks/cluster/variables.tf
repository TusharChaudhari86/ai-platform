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

variable "environments" {
  description = "Environments hosted on this cluster: dev and uat in nonprod, prod in prod. Each gets its own namespace and identities."
  type        = list(string)

  validation {
    condition     = length(var.environments) > 0 && alltrue([for e in var.environments : contains(["dev", "uat", "prod"], e)])
    error_message = "environments must list dev, uat or prod."
  }
}

variable "cluster" {
  description = "Cluster profile; see modules/aro_cluster."
  type = object({
    domain       = string
    version      = string
    fips_enabled = optional(bool, true)
    pod_cidr     = optional(string, "10.128.0.0/14")
    service_cidr = optional(string, "172.30.0.0/16")
  })
}

variable "nodes" {
  description = "Node sizes and starting worker count."
  type = object({
    master_vm_size             = optional(string, "Standard_D8s_v5")
    worker_vm_size             = optional(string, "Standard_D4s_v5")
    worker_disk_size_gb        = optional(number, 128)
    worker_count               = optional(number, 3)
    encryption_at_host_enabled = optional(bool, true)
  })
  default = {}
}

variable "resource_provider_object_id" {
  description = "Object ID of the Azure Red Hat OpenShift resource provider service principal."
  type        = string
}

variable "pull_secret" {
  description = "Red Hat pull secret, supplied by the pipeline from a secret store."
  type        = string
  default     = null
  sensitive   = true
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
