variable "environment" {
  description = "dev, uat or prod; selects apps/<env> and servers/<env>."
  type        = string

  validation {
    condition     = contains(["dev", "uat", "prod"], var.environment)
    error_message = "environment must be dev, uat or prod."
  }
}

variable "manifests_root" {
  description = "Checkout of the onboarding manifest repository at the merged commit. Validated by scripts/onboarding/validate_manifests.py before plan."
  type        = string
}

variable "excluded_app_keys" {
  description = "Apps whose client no longer exists in Entra (from validate_manifests.py --excluded-out). Skipped so they cannot block other apps."
  type        = list(string)
  default     = []
}

variable "platform_api" {
  description = "Outputs of the platform_api module for this environment."
  type = object({
    application_id              = string
    service_principal_object_id = string
    scope_ids                   = map(string)
    role_ids                    = map(string)
  })
}
