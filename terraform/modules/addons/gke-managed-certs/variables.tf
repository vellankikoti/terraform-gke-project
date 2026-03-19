variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "certificates" {
  description = "List of managed certificates to create"
  type = list(object({
    name      = string
    namespace = string
    domains   = list(string)
  }))
  default = []
}

variable "frontend_configs" {
  description = "List of FrontendConfig resources for HTTPS redirect"
  type = list(object({
    name                   = string
    namespace              = string
    redirect_to_https      = bool
    redirect_response_code = string
    ssl_policy             = string
  }))
  default = []
}

variable "create_ssl_policy" {
  description = "Whether to create a GCP SSL policy"
  type        = bool
  default     = true
}

variable "ssl_policy_profile" {
  description = "SSL policy profile (COMPATIBLE, MODERN, RESTRICTED, CUSTOM)"
  type        = string
  default     = "MODERN"
}

variable "min_tls_version" {
  description = "Minimum TLS version for the SSL policy"
  type        = string
  default     = "TLS_1_2"
}
