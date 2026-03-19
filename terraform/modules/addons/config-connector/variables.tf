variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "project_id" {
  description = "Default GCP project ID"
  type        = string
}

variable "connector_contexts" {
  description = "List of ConfigConnectorContext configurations (namespace-scoped mode)"
  type = list(object({
    namespace                       = string
    google_service_account          = string
    project_id                      = optional(string, "")
    create_namespace                = optional(bool, true)
    create_workload_identity_binding = optional(bool, true)
    request_timeout                 = optional(string, "0s")
    state_into_spec                 = optional(string, "Absent")
  }))
  default = []
}

variable "configure_cluster_mode" {
  description = "Configure cluster-scoped Config Connector mode"
  type        = bool
  default     = false
}

variable "cluster_mode" {
  description = "Config Connector mode (cluster or namespaced)"
  type        = string
  default     = "namespaced"
}

variable "cluster_google_service_account" {
  description = "GCP service account for cluster-mode Config Connector"
  type        = string
  default     = ""
}

variable "cluster_state_into_spec" {
  description = "Whether to update spec with observed state (Absent or Merge)"
  type        = string
  default     = "Absent"
}

variable "create_default_project_namespace" {
  description = "Create a default namespace with project annotation"
  type        = bool
  default     = false
}

variable "default_project_namespace" {
  description = "Name of the default project namespace"
  type        = string
  default     = "config-connector"
}

variable "labels" {
  description = "Labels to apply to resources"
  type        = map(string)
  default     = {}
}
