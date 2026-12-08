# Values in environments/<env>/aks.tfvars.

variable "kubernetes_version" {
  description = "Kubernetes minor version, for example 1.36. Patches are applied automatically."
  type        = string
}

variable "aks_sku_tier" {
  description = "Free has no control-plane SLA and costs nothing; Standard adds the SLA."
  type        = string
  default     = "Standard"
}

variable "system_node_pool" {
  description = "System pool: runs cluster add-ons, and workloads too when there is no user pool."
  type = object({
    vm_size         = string
    min_count       = number
    max_count       = number
    os_disk_size_gb = number
  })
  default = {
    vm_size         = "Standard_D2as_v5"
    min_count       = 2
    max_count       = 3
    os_disk_size_gb = 128
  }
}

variable "user_node_pool" {
  description = "Separate pool for workloads. null runs workloads on the system pool, which saves a node."
  type = object({
    vm_size         = string
    min_count       = number
    max_count       = number
    os_disk_size_gb = number
  })
  default = {
    vm_size         = "Standard_D2as_v5"
    min_count       = 2
    max_count       = 5
    os_disk_size_gb = 128
  }

  validation {
    condition     = var.user_node_pool == null || contains(var.subnets, "aks_user")
    error_message = "A user node pool needs the aks_user subnet: add it to subnets in environments/<env>/network.tfvars."
  }
}

variable "aks_outbound_type" {
  description = "loadBalancer without a hub firewall; userDefinedRouting when the foundation stack routes egress to a firewall. Must match its aks_outbound_type output."
  type        = string
  default     = "loadBalancer"
}

variable "private_cluster_enabled" {
  description = "API server only on a private endpoint. false exposes it publicly, admitted only from operator_ips. Changing it replaces the cluster."
  type        = bool
  default     = true
}

variable "run_command_enabled" {
  description = "Allow `az aks command invoke`, the way to run kubectl against the private API server without a VPN or jump host."
  type        = bool
  default     = false
}

variable "container_insights_enabled" {
  description = "Send container logs and metrics to the zone workspace."
  type        = bool
  default     = true
}

variable "mcp_gateway_namespace" {
  description = "Kubernetes namespace mcp-gateway runs in. Must match its Helm release."
  type        = string
}

variable "mcp_gateway_service_account" {
  description = "Kubernetes service account mcp-gateway runs as. Must match its Helm release."
  type        = string
}

variable "diagnostic_log_categories" {
  description = "AKS control-plane log categories sent to the zone workspace. kube-audit alone can produce gigabytes a day."
  type        = list(string)
  default     = ["kube-audit-admin", "guard"]
}

variable "alerts_enabled" {
  description = "Create this stack's metric alerts (they email the zone's action group)."
  type        = bool
  default     = true
}

variable "mcp_gateway_identity_enabled" {
  description = "Create mcp-gateway's workload identity and its rights (Key Vault secrets, MCP and LLM audit hubs, outbox, models, telemetry). Needed once the real mcp-gateway runs on the cluster."
  type        = bool
  default     = true
}

variable "log_ingest_identity_enabled" {
  description = "Create log-ingest's workload identity and rights (logging plan L3). Turn on when the service is deployed."
  type        = bool
  default     = false
}

variable "log_ingest_service_account" {
  description = "Kubernetes service account log-ingest runs as, in mcp_gateway_namespace."
  type        = string
  default     = "log-ingest"
}
