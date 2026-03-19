variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for ingress-nginx"
  type        = string
  default     = "ingress-nginx"
}

variable "chart_version" {
  description = "Helm chart version for ingress-nginx"
  type        = string
  default     = "4.11.3"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 600
}

variable "replica_count" {
  description = "Number of ingress controller replicas"
  type        = number
  default     = 2
}

variable "load_balancer_ip" {
  description = "Static IP address for the load balancer (optional)"
  type        = string
  default     = ""
}

variable "enable_proxy_protocol" {
  description = "Enable proxy protocol for real client IP detection"
  type        = bool
  default     = false
}

variable "min_available" {
  description = "Minimum available pods in PodDisruptionBudget"
  type        = number
  default     = 1
}

variable "resources" {
  description = "Resource requests and limits for the controller"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "100m"
    requests_memory = "128Mi"
    limits_cpu      = "500m"
    limits_memory   = "512Mi"
  }
}

variable "enable_metrics" {
  description = "Enable Prometheus metrics and ServiceMonitor"
  type        = bool
  default     = true
}

variable "default_ssl_certificate" {
  description = "Default SSL certificate in namespace/secret-name format (optional)"
  type        = string
  default     = ""
}

variable "helm_values" {
  description = "Additional Helm values as raw YAML string"
  type        = string
  default     = ""
}
