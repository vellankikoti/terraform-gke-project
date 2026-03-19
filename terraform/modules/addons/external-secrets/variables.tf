variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for External Secrets Operator"
  type        = string
  default     = "external-secrets"
}

variable "chart_version" {
  description = "Helm chart version for external-secrets"
  type        = string
  default     = "0.12.1"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 300
}

variable "replica_count" {
  description = "Number of operator replicas"
  type        = number
  default     = 1
}

variable "webhook_replicas" {
  description = "Number of webhook replicas"
  type        = number
  default     = 1
}

variable "cert_controller_replicas" {
  description = "Number of cert controller replicas"
  type        = number
  default     = 1
}

variable "gcp_service_account_email" {
  description = "GCP service account email for Workload Identity"
  type        = string
}

variable "create_cluster_secret_store" {
  description = "Create a ClusterSecretStore for Google Secret Manager"
  type        = bool
  default     = true
}

variable "secret_store_name" {
  description = "Name of the ClusterSecretStore"
  type        = string
  default     = "gcp-secret-manager"
}

variable "namespace_secret_stores" {
  description = "List of namespace-scoped SecretStores to create"
  type = list(object({
    name                   = string
    namespace              = string
    project_id             = optional(string, "")
    use_workload_identity  = optional(bool, false)
    cluster_location       = optional(string, "")
    k8s_service_account    = optional(string, "default")
  }))
  default = []
}

variable "enable_metrics" {
  description = "Enable Prometheus ServiceMonitor"
  type        = bool
  default     = true
}

variable "create_workload_identity_binding" {
  description = "Create IAM binding for Workload Identity"
  type        = bool
  default     = true
}

variable "helm_values" {
  description = "Additional Helm values as raw YAML string"
  type        = string
  default     = ""
}
