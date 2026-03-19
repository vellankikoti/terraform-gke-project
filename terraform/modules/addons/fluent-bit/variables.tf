variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "cluster_location" {
  description = "GKE cluster location (region or zone)"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for Fluent Bit"
  type        = string
  default     = "logging"
}

variable "chart_version" {
  description = "Helm chart version for Fluent Bit"
  type        = string
  default     = "0.48.3"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 300
}

variable "gcp_service_account_email" {
  description = "GCP service account email for Workload Identity"
  type        = string
}

variable "resources" {
  description = "Resource requests and limits"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "50m"
    requests_memory = "64Mi"
    limits_cpu      = "200m"
    limits_memory   = "256Mi"
  }
}

variable "flush_interval" {
  description = "Flush interval in seconds"
  type        = number
  default     = 5
}

variable "log_level" {
  description = "Fluent Bit log level"
  type        = string
  default     = "info"
}

variable "mem_buf_limit" {
  description = "Memory buffer limit for tail input"
  type        = string
  default     = "5MB"
}

variable "read_from_head" {
  description = "Read log files from the beginning"
  type        = bool
  default     = false
}

variable "output_workers" {
  description = "Number of output workers for stackdriver"
  type        = number
  default     = 1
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
