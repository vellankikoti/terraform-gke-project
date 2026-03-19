# =============================================================================
# Example: Spot VM Node Pool Patterns on GKE
# =============================================================================
# Demonstrates cost-saving patterns using GCP Spot VMs.
# =============================================================================

terraform {
  required_version = ">= 1.6.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0.0"
    }
  }
}

variable "project_id" { type = string }
variable "region" { type = string; default = "us-central1" }
variable "cluster_name" { type = string }
variable "service_account_email" { type = string }

# Spot node pool for general workloads (60-91% savings)
resource "google_container_node_pool" "spot_general" {
  name       = "spot-general"
  project    = var.project_id
  location   = var.region
  cluster    = var.cluster_name
  node_count = 2

  autoscaling {
    min_node_count = 0
    max_node_count = 10
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = "e2-standard-4"
    spot            = true
    disk_size_gb    = 50
    disk_type       = "pd-standard"
    image_type      = "COS_CONTAINERD"
    service_account = var.service_account_email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    labels = {
      "cloud.google.com/gke-spot" = "true"
      "workload-type"             = "general"
    }

    taint {
      key    = "cloud.google.com/gke-spot"
      value  = "true"
      effect = "NO_SCHEDULE"
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }
  }
}

# Spot node pool for batch/CI jobs
resource "google_container_node_pool" "spot_batch" {
  name       = "spot-batch"
  project    = var.project_id
  location   = var.region
  cluster    = var.cluster_name
  node_count = 0

  autoscaling {
    min_node_count = 0
    max_node_count = 20
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = "e2-standard-8"
    spot            = true
    disk_size_gb    = 100
    disk_type       = "pd-ssd"
    image_type      = "COS_CONTAINERD"
    service_account = var.service_account_email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    labels = {
      "cloud.google.com/gke-spot" = "true"
      "workload-type"             = "batch"
    }

    taint {
      key    = "cloud.google.com/gke-spot"
      value  = "true"
      effect = "NO_SCHEDULE"
    }

    taint {
      key    = "workload-type"
      value  = "batch"
      effect = "NO_SCHEDULE"
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}

output "usage_note" {
  value = <<-EOT
    To schedule pods on Spot nodes, add tolerations and nodeSelector:

    spec:
      tolerations:
        - key: "cloud.google.com/gke-spot"
          operator: "Equal"
          value: "true"
          effect: "NoSchedule"
      nodeSelector:
        "cloud.google.com/gke-spot": "true"
  EOT
}
