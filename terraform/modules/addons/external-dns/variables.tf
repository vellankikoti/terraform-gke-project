variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for external-dns"
  type        = string
  default     = "external-dns"
}

variable "chart_version" {
  description = "Helm chart version for external-dns"
  type        = string
  default     = "1.15.0"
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

variable "domain_filters" {
  description = "List of domains to filter DNS records"
  type        = list(string)
  default     = []
}

variable "zone_id_filters" {
  description = "List of Cloud DNS zone IDs to manage"
  type        = list(string)
  default     = []
}

variable "dns_zone_visibility" {
  description = "DNS zone visibility (public or private)"
  type        = string
  default     = "public"
}

variable "policy" {
  description = "DNS record management policy (sync, upsert-only, create-only)"
  type        = string
  default     = "upsert-only"
}

variable "sources" {
  description = "Kubernetes resources to watch for DNS records"
  type        = list(string)
  default     = ["service", "ingress"]
}

variable "txt_prefix" {
  description = "Prefix for TXT ownership records"
  type        = string
  default     = "extdns-"
}

variable "sync_interval" {
  description = "Interval between DNS sync runs"
  type        = string
  default     = "1m"
}

variable "log_level" {
  description = "Log level (debug, info, warning, error)"
  type        = string
  default     = "info"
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
