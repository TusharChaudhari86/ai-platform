variable "name" {
  description = "Identity name, from the naming module."
  type        = string
}

variable "location" {
  description = "Azure location."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the identity."
  type        = string
}

variable "federation" {
  description = "OIDC issuer of the cluster and the Kubernetes service account allowed to use this identity."
  type = object({
    issuer_url      = string
    namespace       = string
    service_account = string
  })

  validation {
    condition     = startswith(var.federation.issuer_url, "https://")
    error_message = "issuer_url must be an HTTPS URL."
  }
}

variable "role_assignments" {
  description = "Roles this identity holds, keyed by a stable name."
  type = map(object({
    scope                = string
    role_definition_name = string
  }))
  default = {}
}

variable "tags" {
  description = "Tags on every resource."
  type        = map(string)
}
