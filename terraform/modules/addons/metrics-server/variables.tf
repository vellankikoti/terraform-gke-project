variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "namespace" {
  description = "Namespace for HPA configuration resources"
  type        = string
  default     = "kube-system"
}

variable "hpa_scale_down_stabilization" {
  description = "HPA scale-down stabilization window in seconds"
  type        = number
  default     = 300
}

variable "hpa_scale_down_percent" {
  description = "Maximum percentage of pods to scale down per period"
  type        = number
  default     = 10
}

variable "hpa_scale_up_stabilization" {
  description = "HPA scale-up stabilization window in seconds"
  type        = number
  default     = 0
}

variable "hpa_scale_up_percent" {
  description = "Maximum percentage of pods to scale up per period"
  type        = number
  default     = 100
}

variable "hpa_scale_up_pods" {
  description = "Maximum number of pods to add per scale-up period"
  type        = number
  default     = 4
}

variable "enable_vpa_config" {
  description = "Enable VPA updater configuration"
  type        = bool
  default     = true
}

variable "vpa_min_replicas" {
  description = "Minimum replicas for VPA to consider eviction"
  type        = number
  default     = 2
}

variable "vpa_eviction_tolerance" {
  description = "VPA eviction tolerance fraction"
  type        = number
  default     = 0.5
}

variable "vpa_eviction_rate_limit" {
  description = "VPA eviction rate limit (evictions per second)"
  type        = number
  default     = 0.1
}

variable "vpa_recommendation_margin" {
  description = "VPA recommendation margin fraction"
  type        = number
  default     = 0.15
}

variable "vpa_update_mode" {
  description = "VPA update mode (Off, Initial, Recreate, Auto)"
  type        = string
  default     = "Auto"
}

variable "enable_kube_dns_vpa" {
  description = "Enable VPA for kube-dns"
  type        = bool
  default     = false
}
