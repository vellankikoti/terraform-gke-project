# =============================================================================
# Bootstrap: GCS Bucket for Terraform Remote State + API Enablement
# =============================================================================
# This creates the GCS bucket for storing Terraform state files and enables
# required GCP APIs. Run this ONCE before deploying any environment.
#
# Usage:
#   terraform init
#   terraform apply -var="project_id=YOUR_PROJECT_ID"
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

provider "google" {
  project = var.project_id
  region  = var.region
}

# -----------------------------------------------------------------------------
# Variables
# -----------------------------------------------------------------------------

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
  default     = "myapp"
}

variable "region" {
  description = "GCP region for state storage"
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Environment label"
  type        = string
  default     = "mgmt"
}

# -----------------------------------------------------------------------------
# Enable Required APIs
# -----------------------------------------------------------------------------

resource "google_project_service" "apis" {
  for_each = toset([
    "container.googleapis.com",
    "compute.googleapis.com",
    "iam.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "servicenetworking.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "cloudkms.googleapis.com",
    "secretmanager.googleapis.com",
    "dns.googleapis.com",
    "binaryauthorization.googleapis.com",
    "containeranalysis.googleapis.com",
  ])

  project = var.project_id
  service = each.value

  disable_dependent_services = false
  disable_on_destroy         = false
}

# -----------------------------------------------------------------------------
# GCS Bucket for Terraform State
# -----------------------------------------------------------------------------

resource "google_storage_bucket" "tfstate" {
  name     = "${var.project_id}-${var.project_name}-tfstate"
  location = var.region
  project  = var.project_id

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  lifecycle_rule {
    action {
      type = "Delete"
    }
    condition {
      num_newer_versions = 5
    }
  }

  labels = {
    environment = var.environment
    project     = var.project_name
    managed-by  = "terraform"
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "bucket_name" {
  description = "GCS bucket name for backend config"
  value       = google_storage_bucket.tfstate.name
}

output "project_id" {
  description = "GCP project ID"
  value       = var.project_id
}

output "backend_config" {
  description = "Copy this into your environment backend.tf"
  value       = <<-EOT
    terraform {
      backend "gcs" {
        bucket = "${google_storage_bucket.tfstate.name}"
        prefix = "<environment>/terraform.tfstate"
      }
    }
  EOT
}
