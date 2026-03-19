variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "vpc_network" {
  description = "VPC network name for Filestore instances"
  type        = string
}

variable "reclaim_policy" {
  description = "Reclaim policy for standard tier (Delete or Retain)"
  type        = string
  default     = "Delete"
}

variable "mount_options" {
  description = "NFS mount options"
  type        = list(string)
  default     = ["hard", "timeo=600", "retrans=3"]
}

variable "labels" {
  description = "Labels to apply to storage classes"
  type        = map(string)
  default = {
    "managed-by" = "terraform"
  }
}

variable "create_premium_class" {
  description = "Create Filestore Premium storage class"
  type        = bool
  default     = false
}

variable "create_enterprise_class" {
  description = "Create Filestore Enterprise (multishare) storage class"
  type        = bool
  default     = false
}

variable "enterprise_max_volume_size" {
  description = "Max volume size for enterprise multishare"
  type        = string
  default     = "128Gi"
}

variable "enterprise_instance_storage_gb" {
  description = "Instance storage size in GB for enterprise tier"
  type        = number
  default     = 1024
}

variable "create_snapshot_class" {
  description = "Create VolumeSnapshotClass for Filestore"
  type        = bool
  default     = true
}
