# Values in environments/<env>/onboarding.tfvars (none needed by default).

variable "manifest_dir" {
  description = "Folder with one YAML manifest per application. null uses environments/<env>/onboarding."
  type        = string
  default     = null
}
