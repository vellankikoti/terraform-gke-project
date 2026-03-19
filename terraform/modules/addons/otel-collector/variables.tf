variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for OpenTelemetry Collector"
  type        = string
  default     = "otel-system"
}

variable "chart_version" {
  description = "Helm chart version for opentelemetry-collector"
  type        = string
  default     = "0.108.0"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 300
}

variable "mode" {
  description = "Collector deployment mode (deployment, daemonset, statefulset)"
  type        = string
  default     = "deployment"
}

variable "replica_count" {
  description = "Number of collector replicas (deployment mode)"
  type        = number
  default     = 2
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
    requests_cpu    = "200m"
    requests_memory = "256Mi"
    limits_cpu      = "1"
    limits_memory   = "1Gi"
  }
}

variable "enable_metrics" {
  description = "Enable Prometheus metrics port"
  type        = bool
  default     = true
}

variable "enable_self_metrics" {
  description = "Enable self-monitoring via Prometheus receiver"
  type        = bool
  default     = true
}

variable "metric_prefix" {
  description = "Metric prefix for Google Cloud Monitoring"
  type        = string
  default     = "custom.googleapis.com"
}

variable "trace_attribute_mappings" {
  description = "Attribute mappings for Cloud Trace"
  type = list(object({
    key           = string
    replacement   = string
  }))
  default = []
}

variable "debug_verbosity" {
  description = "Debug exporter verbosity (basic, normal, detailed)"
  type        = string
  default     = "basic"
}

variable "create_workload_identity_binding" {
  description = "Create IAM binding for Workload Identity"
  type        = bool
  default     = true
}
