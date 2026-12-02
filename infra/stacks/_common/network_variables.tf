# Declared by the stacks that build or use the environment's subnets
# (foundation, aks, data); value from environments/<env>/network.tfvars, which
# ./tf passes to every stack that links this file as common_network.tf.
# Edit it here only.

variable "subnets" {
  description = <<-EOT
    Subnets the environment has. Each keeps its own quarter of the VNet range,
    so adding one later never moves the others. aks_system and apim are always
    needed; aks_user only with a user node pool; private_endpoints only with
    private endpoints.
  EOT
  type        = list(string)
  default     = ["aks_system", "aks_user", "private_endpoints", "apim"]

  validation {
    condition = (
      alltrue([for s in var.subnets : contains(["aks_system", "aks_user", "private_endpoints", "apim"], s)]) &&
      contains(var.subnets, "aks_system") && contains(var.subnets, "apim")
    )
    error_message = "subnets holds aks_system, aks_user, private_endpoints or apim, and always aks_system and apim."
  }
}
