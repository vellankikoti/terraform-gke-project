variable "cluster_name" {
  description = "Name of the GKE cluster"
  type        = string
}

variable "reclaim_policy" {
  description = "Reclaim policy for storage classes (Delete or Retain)"
  type        = string
  default     = "Delete"
}

variable "volume_binding_mode" {
  description = "Volume binding mode (WaitForFirstConsumer or Immediate)"
  type        = string
  default     = "WaitForFirstConsumer"
}

variable "allow_volume_expansion" {
  description = "Allow volume expansion"
  type        = bool
  default     = true
}

variable "fs_type" {
  description = "Filesystem type (ext4 or xfs)"
  type        = string
  default     = "ext4"
}

variable "default_storage_class" {
  description = "Which storage class to mark as default (pd-standard, pd-ssd, pd-balanced)"
  type        = string
  default     = "pd-balanced"
}

variable "allowed_zones" {
  description = "List of zones for topology-aware provisioning"
  type        = list(string)
}

variable "labels" {
  description = "Labels to apply to storage classes"
  type        = map(string)
  default = {
    "managed-by" = "terraform"
  }
}

variable "create_regional_storage_class" {
  description = "Create a regional PD storage class for HA workloads"
  type        = bool
  default     = false
}

variable "create_snapshot_class" {
  description = "Create a VolumeSnapshotClass for PD CSI"
  type        = bool
  default     = true
}

variable "snapshot_deletion_policy" {
  description = "Deletion policy for volume snapshots (Delete or Retain)"
  type        = string
  default     = "Delete"
}
