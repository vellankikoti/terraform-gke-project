variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for Grafana"
  type        = string
  default     = "monitoring"
}

variable "chart_version" {
  description = "Helm chart version for Grafana"
  type        = string
  default     = "8.8.2"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 600
}

variable "replica_count" {
  description = "Number of Grafana replicas"
  type        = number
  default     = 1
}

variable "admin_user" {
  description = "Grafana admin username"
  type        = string
  default     = "admin"
}

variable "admin_password" {
  description = "Grafana admin password"
  type        = string
  sensitive   = true
}

variable "prometheus_url" {
  description = "Prometheus server URL for data source"
  type        = string
  default     = "http://prometheus-kube-prometheus-prometheus.monitoring.svc.cluster.local:9090"
}

variable "persistence_enabled" {
  description = "Enable persistent storage for Grafana"
  type        = bool
  default     = true
}

variable "storage_class" {
  description = "Storage class for Grafana PVC"
  type        = string
  default     = "pd-balanced"
}

variable "storage_size" {
  description = "Storage size for Grafana PVC"
  type        = string
  default     = "10Gi"
}

variable "service_type" {
  description = "Kubernetes service type"
  type        = string
  default     = "ClusterIP"
}

variable "ingress_enabled" {
  description = "Enable Ingress for Grafana"
  type        = bool
  default     = false
}

variable "ingress_class_name" {
  description = "Ingress class name"
  type        = string
  default     = "nginx"
}

variable "ingress_host" {
  description = "Ingress hostname for Grafana"
  type        = string
  default     = ""
}

variable "ingress_tls_secret" {
  description = "TLS secret name for Ingress"
  type        = string
  default     = ""
}

variable "dashboard_ids" {
  description = "Map of dashboard config map names to import"
  type        = map(string)
  default     = {}
}

variable "helm_values" {
  description = "Additional Helm values as raw YAML string"
  type        = string
  default     = ""
}
