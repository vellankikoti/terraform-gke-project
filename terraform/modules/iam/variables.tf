variable "cluster_name" {
  description = "GKE cluster name"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "cluster_admin_members" {
  description = "List of IAM members for cluster admin access (e.g., user:admin@example.com)"
  type        = list(string)
  default     = []
}

variable "cluster_developer_members" {
  description = "List of IAM members for developer access"
  type        = list(string)
  default     = []
}

variable "cluster_viewer_members" {
  description = "List of IAM members for viewer access"
  type        = list(string)
  default     = []
}

variable "workload_identities" {
  description = "Map of workload identities with Kubernetes SA binding"
  type = map(object({
    namespace            = string
    service_account_name = string
    roles                = list(string)
  }))
  default = {}
}

variable "create_cicd_sa" {
  description = "Create a CI/CD service account"
  type        = bool
  default     = false
}

variable "labels" {
  description = "Labels for resources"
  type        = map(string)
  default     = {}
}
