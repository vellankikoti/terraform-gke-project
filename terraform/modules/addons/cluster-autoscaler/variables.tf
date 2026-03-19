variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "location" {
  description = "GKE cluster location (region or zone)"
  type        = string
}

variable "enable_nap" {
  description = "Enable Node Auto-Provisioning"
  type        = bool
  default     = true
}

variable "resource_limits" {
  description = "Resource limits for NAP"
  type = list(object({
    resource_type = string
    minimum       = number
    maximum       = number
  }))
  default = [
    {
      resource_type = "cpu"
      minimum       = 1
      maximum       = 100
    },
    {
      resource_type = "memory"
      minimum       = 1
      maximum       = 400
    }
  ]
}

variable "nap_service_account" {
  description = "Service account email for NAP-provisioned nodes"
  type        = string
  default     = ""
}

variable "nap_oauth_scopes" {
  description = "OAuth scopes for NAP-provisioned nodes"
  type        = list(string)
  default = [
    "https://www.googleapis.com/auth/cloud-platform",
  ]
}

variable "auto_upgrade" {
  description = "Enable auto-upgrade for NAP nodes"
  type        = bool
  default     = true
}

variable "auto_repair" {
  description = "Enable auto-repair for NAP nodes"
  type        = bool
  default     = true
}

variable "max_surge" {
  description = "Max surge during node upgrades"
  type        = number
  default     = 1
}

variable "max_unavailable" {
  description = "Max unavailable during node upgrades"
  type        = number
  default     = 0
}

variable "disk_size_gb" {
  description = "Disk size in GB for NAP nodes"
  type        = number
  default     = 100
}

variable "disk_type" {
  description = "Disk type for NAP nodes (pd-standard, pd-ssd, pd-balanced)"
  type        = string
  default     = "pd-balanced"
}

variable "enable_secure_boot" {
  description = "Enable Secure Boot on NAP nodes"
  type        = bool
  default     = true
}

variable "autoscaling_profile" {
  description = "Autoscaling profile (BALANCED or OPTIMIZE_UTILIZATION)"
  type        = string
  default     = "BALANCED"
}

variable "enable_priority_expander" {
  description = "Enable priority-based expander ConfigMap"
  type        = bool
  default     = false
}

variable "priority_expander_config" {
  description = "YAML content for priority expander ConfigMap"
  type        = string
  default     = ""
}
