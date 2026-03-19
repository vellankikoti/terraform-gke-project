variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "vpa_policies" {
  description = "List of VPA policies to create"
  type = list(object({
    name               = string
    namespace          = string
    target_api_version = string
    target_kind        = string
    target_name        = string
    update_mode        = string
    min_replicas       = optional(number, 2)
    container_policies = list(object({
      container_name       = string
      min_cpu              = string
      min_memory           = string
      max_cpu              = string
      max_memory           = string
      controlled_resources = list(string)
      controlled_values    = optional(string, "RequestsAndLimits")
      mode                 = optional(string, "Auto")
    }))
  }))
  default = []
}

variable "enable_system_vpas" {
  description = "Create VPA policies for GKE system components"
  type        = bool
  default     = false
}

variable "system_vpa_update_mode" {
  description = "Update mode for system VPAs (Off, Initial, Recreate, Auto)"
  type        = string
  default     = "Off"
}

variable "create_recommender_config" {
  description = "Create VPA recommender tuning ConfigMap"
  type        = bool
  default     = false
}

variable "recommendation_margin_fraction" {
  description = "Safety margin fraction for VPA recommendations"
  type        = number
  default     = 0.15
}

variable "pod_min_cpu_milli" {
  description = "Minimum CPU recommendation in millicores"
  type        = number
  default     = 25
}

variable "pod_min_mem_mb" {
  description = "Minimum memory recommendation in MB"
  type        = number
  default     = 64
}

variable "target_cpu_percentile" {
  description = "Target CPU usage percentile for recommendations"
  type        = number
  default     = 0.9
}

variable "target_mem_percentile" {
  description = "Target memory usage percentile for recommendations"
  type        = number
  default     = 0.9
}
