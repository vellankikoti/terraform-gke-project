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

variable "namespace" {
  description = "Kubernetes namespace for Karpenter"
  type        = string
  default     = "karpenter"
}

# --- Strategy selection ---
variable "use_nap" {
  description = "Use GKE Node Auto-Provisioning (production-ready)"
  type        = bool
  default     = true
}

variable "use_karpenter" {
  description = "Use Karpenter (preview on GKE)"
  type        = bool
  default     = false
}

# --- NAP variables ---
variable "nap_resource_limits" {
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
  description = "Service account email for NAP nodes"
  type        = string
  default     = ""
}

variable "nap_disk_size_gb" {
  description = "Disk size in GB for provisioned nodes"
  type        = number
  default     = 100
}

variable "nap_disk_type" {
  description = "Disk type for provisioned nodes"
  type        = string
  default     = "pd-balanced"
}

variable "autoscaling_profile" {
  description = "Autoscaling profile (BALANCED or OPTIMIZE_UTILIZATION)"
  type        = string
  default     = "BALANCED"
}

# --- Karpenter variables ---
variable "karpenter_chart_version" {
  description = "Karpenter Helm chart version"
  type        = string
  default     = "1.3.2"
}

variable "timeout" {
  description = "Helm release timeout in seconds"
  type        = number
  default     = 600
}

variable "karpenter_replicas" {
  description = "Number of Karpenter controller replicas"
  type        = number
  default     = 2
}

variable "karpenter_gcp_sa_email" {
  description = "GCP service account for Karpenter Workload Identity"
  type        = string
  default     = ""
}

variable "node_class_name" {
  description = "Name of the GKENodeClass resource"
  type        = string
  default     = "default"
}

variable "karpenter_machine_families" {
  description = "Machine type families for Karpenter to use"
  type        = string
  default     = "n2-standard-4"
}

variable "karpenter_capacity_types" {
  description = "Capacity types (on-demand, spot)"
  type        = list(string)
  default     = ["on-demand"]
}

variable "karpenter_cpu_limit" {
  description = "CPU limit for Karpenter NodePool"
  type        = string
  default     = "100"
}

variable "karpenter_memory_limit" {
  description = "Memory limit for Karpenter NodePool"
  type        = string
  default     = "400Gi"
}

variable "karpenter_consolidation_policy" {
  description = "Karpenter consolidation policy (WhenEmpty, WhenUnderutilized)"
  type        = string
  default     = "WhenUnderutilized"
}

variable "karpenter_consolidate_after" {
  description = "Time to wait before consolidating nodes"
  type        = string
  default     = "30s"
}

variable "helm_values" {
  description = "Additional Helm values as raw YAML string"
  type        = string
  default     = ""
}
