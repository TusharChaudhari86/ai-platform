# Values in environments/<env>/identity.tfvars.

variable "preauthorize_azure_cli" {
  description = "Let the Azure CLI request tokens for the platform API without a consent prompt, for testing from a laptop. Off for production."
  type        = bool
  default     = false
}

variable "group_membership_claims" {
  description = "Which groups the platform and mcp-gateway tokens carry in the groups claim. ApplicationGroup: only the access groups assigned to the API."
  type        = list(string)
  default     = ["ApplicationGroup"]
}
