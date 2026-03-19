variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for Prometheus"
  type        = string
  default     = "monitoring"
}

variable "chart_version" {
  description = "Helm chart version for kube-prometheus-stack"
  type        = string
  default     = "65.8.1"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 900
}

variable "prometheus_replicas" {
  description = "Number of Prometheus replicas"
  type        = number
  default     = 1
}

variable "retention" {
  description = "Data retention period"
  type        = string
  default     = "15d"
}

variable "retention_size" {
  description = "Maximum data retention size"
  type        = string
  default     = "40GB"
}

variable "storage_class" {
  description = "Storage class for Prometheus PVC"
  type        = string
  default     = "pd-ssd"
}

variable "storage_size" {
  description = "Storage size for Prometheus PVC"
  type        = string
  default     = "50Gi"
}

variable "resources" {
  description = "Resource requests and limits for Prometheus"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "500m"
    requests_memory = "512Mi"
    limits_memory   = "2Gi"
  }
}

variable "enable_alertmanager" {
  description = "Enable Alertmanager"
  type        = bool
  default     = true
}

variable "alertmanager_replicas" {
  description = "Number of Alertmanager replicas"
  type        = number
  default     = 1
}

variable "enable_bundled_grafana" {
  description = "Enable the Grafana bundled with kube-prometheus-stack"
  type        = bool
  default     = false
}

variable "enable_thanos_sidecar" {
  description = "Enable Thanos sidecar for long-term storage"
  type        = bool
  default     = false
}

variable "helm_values" {
  description = "Additional Helm values as raw YAML string"
  type        = string
  default     = ""
}
