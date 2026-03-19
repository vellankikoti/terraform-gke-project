variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for Reloader"
  type        = string
  default     = "reloader"
}

variable "chart_version" {
  description = "Helm chart version for Reloader"
  type        = string
  default     = "1.2.1"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 300
}

variable "watch_globally" {
  description = "Watch all namespaces for ConfigMap/Secret changes"
  type        = bool
  default     = true
}

variable "argo_rollouts_support" {
  description = "Enable Argo Rollouts support"
  type        = bool
  default     = false
}

variable "reload_strategy" {
  description = "Reload strategy (default, env-vars, annotations)"
  type        = string
  default     = "default"
}

variable "reload_on_create" {
  description = "Trigger reload when a ConfigMap/Secret is created"
  type        = bool
  default     = false
}

variable "sync_after_restart" {
  description = "Sync resource status after restart"
  type        = bool
  default     = false
}

variable "namespaces_to_ignore" {
  description = "Namespaces to ignore for watching"
  type        = list(string)
  default     = []
}

variable "log_format" {
  description = "Log format (json or text)"
  type        = string
  default     = "json"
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
    requests_cpu    = "10m"
    requests_memory = "32Mi"
    limits_cpu      = "100m"
    limits_memory   = "128Mi"
  }
}

variable "enable_metrics" {
  description = "Enable Prometheus ServiceMonitor"
  type        = bool
  default     = true
}

variable "helm_values" {
  description = "Additional Helm values as raw YAML string"
  type        = string
  default     = ""
}
