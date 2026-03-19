variable "cluster_name" {
  description = "GKE cluster name"
  type        = string
}

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
}

variable "vpc_id" {
  description = "VPC network self link"
  type        = string
}

variable "subnet_id" {
  description = "Subnet self link for GKE nodes"
  type        = string
}

variable "pods_secondary_range_name" {
  description = "Name of the secondary range for pods"
  type        = string
}

variable "services_secondary_range_name" {
  description = "Name of the secondary range for services"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version (used when release_channel is UNSPECIFIED)"
  type        = string
  default     = "1.28"
}

variable "release_channel" {
  description = "Release channel (RAPID, REGULAR, STABLE, UNSPECIFIED)"
  type        = string
  default     = "REGULAR"

  validation {
    condition     = contains(["RAPID", "REGULAR", "STABLE", "UNSPECIFIED"], var.release_channel)
    error_message = "release_channel must be RAPID, REGULAR, STABLE, or UNSPECIFIED."
  }
}

variable "private_cluster" {
  description = "Enable private cluster (nodes have no public IPs)"
  type        = bool
  default     = false
}

variable "master_ipv4_cidr_block" {
  description = "CIDR block for GKE master (only for private clusters)"
  type        = string
  default     = "172.16.0.0/28"
}

variable "master_authorized_networks" {
  description = "CIDRs authorized to access the GKE master"
  type = list(object({
    cidr_block   = string
    display_name = string
  }))
  default = []
}

variable "enable_binary_authorization" {
  description = "Enable Binary Authorization"
  type        = bool
  default     = false
}

variable "enable_shielded_nodes" {
  description = "Enable Shielded GKE Nodes"
  type        = bool
  default     = true
}

variable "dataplane_v2" {
  description = "Enable Dataplane V2 (eBPF-based networking)"
  type        = bool
  default     = true
}

variable "logging_service" {
  description = "Logging service"
  type        = string
  default     = "logging.googleapis.com/kubernetes"
}

variable "monitoring_service" {
  description = "Monitoring service"
  type        = string
  default     = "monitoring.googleapis.com/kubernetes"
}

variable "enable_managed_prometheus" {
  description = "Enable Google Cloud Managed Prometheus"
  type        = bool
  default     = false
}

variable "enable_secret_encryption" {
  description = "Enable secret encryption with Cloud KMS"
  type        = bool
  default     = false
}

variable "enable_nap" {
  description = "Enable Node Auto-Provisioning"
  type        = bool
  default     = false
}

variable "nap_min_cpu" {
  description = "NAP minimum CPU cores"
  type        = number
  default     = 0
}

variable "nap_max_cpu" {
  description = "NAP maximum CPU cores"
  type        = number
  default     = 100
}

variable "nap_min_memory" {
  description = "NAP minimum memory (GB)"
  type        = number
  default     = 0
}

variable "nap_max_memory" {
  description = "NAP maximum memory (GB)"
  type        = number
  default     = 400
}

variable "enable_vpa" {
  description = "Enable Vertical Pod Autoscaling"
  type        = bool
  default     = true
}

variable "default_node_pool" {
  description = "Default (system) node pool configuration"
  type = object({
    name         = string
    machine_type = string
    min_count    = number
    max_count    = number
    node_count   = number
    disk_size_gb = number
    disk_type    = string
    image_type   = string
    labels       = map(string)
    taints       = list(object({ key = string, value = string, effect = string }))
  })
  default = {
    name         = "system"
    machine_type = "e2-standard-2"
    min_count    = 1
    max_count    = 3
    node_count   = 2
    disk_size_gb = 50
    disk_type    = "pd-standard"
    image_type   = "COS_CONTAINERD"
    labels       = {}
    taints       = []
  }
}

variable "additional_node_pools" {
  description = "Additional (user) node pools"
  type = map(object({
    machine_type = string
    min_count    = number
    max_count    = number
    node_count   = number
    disk_size_gb = number
    disk_type    = string
    image_type   = string
    spot         = bool
    labels       = map(string)
    taints       = list(object({ key = string, value = string, effect = string }))
    tags         = list(string)
  }))
  default = {}
}

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "labels" {
  description = "Labels for resources"
  type        = map(string)
  default     = {}
}
