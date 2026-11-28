variable "environment" {
  description = "dev, uat or prod."
  type        = string
}

variable "identifier_uri" {
  description = "Platform API identifier URI; the application is found by it."
  type        = string
}

variable "manifests_root" {
  description = "Checkout of the onboarding manifest repository at the merged commit."
  type        = string
}

variable "excluded_app_keys" {
  description = "Apps whose Entra client no longer exists (validator --excluded-out)."
  type        = list(string)
  default     = []
}
