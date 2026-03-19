variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for Argo CD"
  type        = string
  default     = "argocd"
}

variable "chart_version" {
  description = "Helm chart version for Argo CD"
  type        = string
  default     = "7.7.11"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 600
}

variable "ha_enabled" {
  description = "Enable HA mode with multiple replicas"
  type        = bool
  default     = false
}

variable "server_service_type" {
  description = "Service type for Argo CD server"
  type        = string
  default     = "ClusterIP"
}

variable "ingress_enabled" {
  description = "Enable Ingress for Argo CD server"
  type        = bool
  default     = false
}

variable "ingress_class_name" {
  description = "Ingress class name"
  type        = string
  default     = "nginx"
}

variable "server_host" {
  description = "Hostname for Argo CD server"
  type        = string
  default     = ""
}

variable "ingress_tls_secret" {
  description = "TLS secret name for Ingress"
  type        = string
  default     = ""
}

variable "admin_password_bcrypt" {
  description = "Bcrypt-hashed admin password"
  type        = string
  sensitive   = true
  default     = ""
}

variable "repo_credentials" {
  description = "Map of repository credentials"
  type = map(object({
    url = string
  }))
  default   = {}
  sensitive = true
}

variable "enable_notifications" {
  description = "Enable Argo CD notifications controller"
  type        = bool
  default     = false
}

variable "enable_metrics" {
  description = "Enable Prometheus metrics and ServiceMonitor"
  type        = bool
  default     = true
}

variable "enable_dex" {
  description = "Enable Dex SSO integration"
  type        = bool
  default     = false
}

variable "create_default_project" {
  description = "Create a default AppProject"
  type        = bool
  default     = true
}

variable "default_project_source_repos" {
  description = "Allowed source repositories for default project"
  type        = list(string)
  default     = ["*"]
}

variable "default_project_destinations" {
  description = "Allowed destinations for default project"
  type = list(object({
    server    = string
    namespace = string
  }))
  default = [
    {
      server    = "https://kubernetes.default.svc"
      namespace = "*"
    }
  ]
}

variable "helm_values" {
  description = "Additional Helm values as raw YAML string"
  type        = string
  default     = ""
}
