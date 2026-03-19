variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for cert-manager"
  type        = string
  default     = "cert-manager"
}

variable "chart_version" {
  description = "Helm chart version for cert-manager"
  type        = string
  default     = "v1.16.2"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 600
}

variable "replica_count" {
  description = "Number of cert-manager controller replicas"
  type        = number
  default     = 1
}

variable "gcp_service_account_email" {
  description = "GCP service account email for Cloud DNS solver (Workload Identity)"
  type        = string
}

variable "acme_email" {
  description = "Email address for ACME/Let's Encrypt registration"
  type        = string
}

variable "create_cluster_issuers" {
  description = "Create Let's Encrypt ClusterIssuers (staging + production)"
  type        = bool
  default     = true
}

variable "issuer_selector" {
  description = "Optional selector for ClusterIssuer DNS01 solver"
  type        = map(any)
  default     = null
}

variable "enable_metrics" {
  description = "Enable Prometheus metrics and ServiceMonitor"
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
