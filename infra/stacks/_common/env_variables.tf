# Declared by every environment stack; value from environments/<env>/env.tfvars.
# This file is linked into each environment stack as common_env.tf: edit it here only.

variable "environment" {
  description = "dev, uat or prod."
  type        = string
}
