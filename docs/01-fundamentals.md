# Terraform Core Concepts with GCP

## Table of Contents
1. [What is Terraform?](#what-is-terraform)
2. [HCL Syntax Fundamentals](#hcl-syntax-fundamentals)
3. [GCP Providers](#gcp-providers)
4. [Resources and Data Sources](#resources-and-data-sources)
5. [Variables, Locals, and Outputs](#variables-locals-and-outputs)
6. [State Management with GCS](#state-management-with-gcs)
7. [Terraform Workflow](#terraform-workflow)
8. [GCP-Specific Concepts](#gcp-specific-concepts)

---

## What is Terraform?

Terraform is an Infrastructure as Code (IaC) tool created by HashiCorp. It lets you define
cloud resources in declarative configuration files, then provisions and manages those resources
through provider APIs. For GCP, Terraform communicates with Google Cloud APIs to create VPCs,
GKE clusters, IAM bindings, and everything else.

Key properties of Terraform:

- **Declarative**: You describe the desired end state, not the steps to get there.
- **Idempotent**: Running `terraform apply` multiple times produces the same result.
- **Provider-based**: Each cloud or service has a provider plugin that translates HCL into API calls.
- **State-driven**: Terraform tracks what it has created in a state file, enabling diffs and lifecycle management.

### Why Terraform for GCP?

Google provides its own IaC tool (Deployment Manager) and supports Pulumi, Crossplane, and others.
Terraform remains the most popular choice because:

- The `google` and `google-beta` providers are maintained by Google engineers alongside HashiCorp.
- Multi-cloud support: the same workflow manages GCP, AWS, Azure, and third-party services.
- Massive community: thousands of modules on the Terraform Registry, including Google's official modules.
- Mature ecosystem: testing frameworks, linters, cost estimators, and CI/CD integrations.

---

## HCL Syntax Fundamentals

HashiCorp Configuration Language (HCL) is the language used to write Terraform configurations.

### Blocks

Everything in HCL is a block. The general form is:

```hcl
block_type "label_1" "label_2" {
  argument = "value"

  nested_block {
    nested_argument = "nested_value"
  }
}
```

### Common Data Types

```hcl
# String
name = "my-gke-cluster"

# Number
node_count = 3

# Boolean
enable_private_nodes = true

# List
zones = ["us-central1-a", "us-central1-b", "us-central1-c"]

# Map
labels = {
  environment = "production"
  team        = "platform"
  managed_by  = "terraform"
}

# Object (typed map)
node_config = {
  machine_type = "e2-standard-4"
  disk_size_gb = 100
  disk_type    = "pd-ssd"
}
```

### String Interpolation and Expressions

```hcl
# Interpolation
subnet_name = "${var.project_id}-subnet-${var.environment}"

# Conditional
machine_type = var.environment == "prod" ? "n2-standard-8" : "e2-medium"

# For expression (transform a list)
zone_list = [for z in var.zones : "us-central1-${z}"]

# For expression (transform a map)
upper_labels = { for k, v in var.labels : k => upper(v) }

# Splat expression
node_pool_names = google_container_node_pool.pools[*].name
```

### Built-in Functions

Terraform provides over 100 built-in functions:

```hcl
# String functions
cluster_name = lower("My-GKE-Cluster")       # "my-gke-cluster"
formatted    = format("%s-%s", var.env, "gke") # "prod-gke"
joined       = join("-", ["us", "central1"])    # "us-central1"

# Collection functions
first_zone   = element(var.zones, 0)
merged       = merge(var.default_labels, var.extra_labels)
keys_list    = keys(var.labels)
flat_list    = flatten([var.primary_ranges, var.secondary_ranges])

# Filesystem functions
startup      = file("${path.module}/scripts/startup.sh")
template     = templatefile("${path.module}/templates/config.yaml.tpl", {
  cluster_name = var.cluster_name
  namespace    = var.namespace
})

# Encoding
user_data    = base64encode(file("${path.module}/cloud-init.yaml"))
parsed       = yamldecode(file("${path.module}/values.yaml"))

# Numeric / IP
cidr_block   = cidrsubnet("10.0.0.0/16", 8, 1)  # "10.0.1.0/24"
```

---

## GCP Providers

### The google Provider

The `google` provider is the primary provider for GCP resources:

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
```

### The google-beta Provider

Some GCP features are in beta and require the `google-beta` provider:

```hcl
provider "google-beta" {
  project = var.project_id
  region  = var.region
}

# Using the beta provider for a resource
resource "google_container_cluster" "primary" {
  provider = google-beta

  name     = "my-cluster"
  location = var.region

  # Beta feature: Dataplane V2
  datapath_provider = "ADVANCED_DATAPATH"

  # Beta feature: Gateway API
  gateway_api_config {
    channel = "CHANNEL_STANDARD"
  }
}
```

### Provider Authentication

Terraform authenticates with GCP in several ways (in order of precedence):

```hcl
# Method 1: Service account key file (not recommended for production)
provider "google" {
  credentials = file("service-account-key.json")
  project     = var.project_id
  region      = var.region
}

# Method 2: Application Default Credentials (recommended for local dev)
# Run: gcloud auth application-default login
# No credentials argument needed -- Terraform finds them automatically.

# Method 3: Workload Identity Federation (recommended for CI/CD)
# The CI/CD runner exchanges an OIDC token for a GCP access token.
# No key file needed. This is the most secure approach.

# Method 4: Service account impersonation
provider "google" {
  impersonate_service_account = "terraform@my-project.iam.gserviceaccount.com"
  project                     = var.project_id
  region                      = var.region
}
```

### Provider Aliases

When you need to manage resources across multiple projects or regions:

```hcl
provider "google" {
  alias   = "networking"
  project = var.host_project_id
  region  = var.region
}

provider "google" {
  alias   = "workload"
  project = var.service_project_id
  region  = var.region
}

resource "google_compute_network" "shared_vpc" {
  provider = google.networking
  name     = "shared-vpc"
}

resource "google_container_cluster" "app" {
  provider = google.workload
  name     = "app-cluster"
  location = var.region
  network  = google_compute_network.shared_vpc.self_link
}
```

---

## Resources and Data Sources

### Resources

Resources are the primary building blocks. Each resource maps to one GCP API object:

```hcl
# Create a VPC network
resource "google_compute_network" "main" {
  name                    = "${var.project_id}-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

# Create a subnet with secondary ranges for GKE
resource "google_compute_subnetwork" "gke" {
  name          = "${var.project_id}-gke-subnet"
  ip_cidr_range = "10.0.0.0/20"
  region        = var.region
  network       = google_compute_network.main.id

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.4.0.0/14"
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.8.0.0/20"
  }

  private_ip_google_access = true
}
```

### Data Sources

Data sources read existing resources without creating or modifying them:

```hcl
# Read information about the current project
data "google_project" "current" {}

# Look up an existing network
data "google_compute_network" "existing" {
  name = "existing-vpc"
}

# Get the latest GKE master version for a release channel
data "google_container_engine_versions" "central1" {
  location       = var.region
  version_prefix = "1.28."
}

# Get current client config (used by kubernetes and helm providers)
data "google_client_config" "default" {}

# Look up a service account
data "google_service_account" "gke_sa" {
  account_id = "gke-node-sa"
}

# Usage in another resource
resource "google_container_cluster" "primary" {
  name               = "primary"
  location           = var.region
  network            = data.google_compute_network.existing.id
  min_master_version = data.google_container_engine_versions.central1.latest_master_version
}
```

### Resource Meta-Arguments

```hcl
# count - create multiple instances
resource "google_compute_firewall" "rules" {
  count   = length(var.firewall_rules)
  name    = var.firewall_rules[count.index].name
  network = google_compute_network.main.id

  allow {
    protocol = var.firewall_rules[count.index].protocol
    ports    = var.firewall_rules[count.index].ports
  }
}

# for_each - create instances from a map or set
resource "google_container_node_pool" "pools" {
  for_each = var.node_pools

  name       = each.key
  cluster    = google_container_cluster.primary.id
  node_count = each.value.node_count

  node_config {
    machine_type = each.value.machine_type
    disk_size_gb = each.value.disk_size_gb
  }
}

# depends_on - explicit dependency
resource "google_container_cluster" "primary" {
  depends_on = [google_project_service.container_api]
  # ...
}

# lifecycle - control resource behavior
resource "google_container_node_pool" "primary" {
  lifecycle {
    create_before_destroy = true
    ignore_changes        = [node_count]  # Managed by autoscaler
  }
}
```

---

## Variables, Locals, and Outputs

### Input Variables

```hcl
# variables.tf

variable "project_id" {
  description = "The GCP project ID"
  type        = string
  # No default -- must be provided
}

variable "region" {
  description = "The GCP region for resources"
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Environment name"
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "node_pools" {
  description = "Map of node pool configurations"
  type = map(object({
    machine_type   = string
    node_count     = number
    disk_size_gb   = number
    spot           = optional(bool, false)
    taints         = optional(list(object({
      key    = string
      value  = string
      effect = string
    })), [])
  }))
}
```

### Locals

Locals are computed values used to reduce repetition:

```hcl
locals {
  cluster_name = "${var.project_id}-${var.environment}-gke"

  default_labels = {
    project     = var.project_id
    environment = var.environment
    managed_by  = "terraform"
    team        = var.team
  }

  # Merge default labels with any extra labels
  all_labels = merge(local.default_labels, var.extra_labels)

  # Compute the master CIDR based on environment
  master_ipv4_cidr = {
    dev     = "172.16.0.0/28"
    staging = "172.16.0.16/28"
    prod    = "172.16.0.32/28"
  }[var.environment]
}
```

### Outputs

```hcl
output "cluster_endpoint" {
  description = "The GKE cluster endpoint"
  value       = google_container_cluster.primary.endpoint
  sensitive   = true
}

output "cluster_ca_certificate" {
  description = "The cluster CA certificate (base64 encoded)"
  value       = google_container_cluster.primary.master_auth[0].cluster_ca_certificate
  sensitive   = true
}

output "kubeconfig_command" {
  description = "Command to configure kubectl"
  value       = "gcloud container clusters get-credentials ${google_container_cluster.primary.name} --region ${var.region} --project ${var.project_id}"
}
```

---

## State Management with GCS

### Remote State Backend

For team collaboration, store state in a Google Cloud Storage bucket:

```hcl
terraform {
  backend "gcs" {
    bucket = "my-project-terraform-state"
    prefix = "gke/dev"
  }
}
```

### Creating the State Bucket (Bootstrap)

The state bucket itself must be created before Terraform can use it. This is a bootstrap step:

```hcl
# bootstrap/main.tf
resource "google_storage_bucket" "terraform_state" {
  name          = "${var.project_id}-terraform-state"
  location      = "US"
  force_destroy = false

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

  uniform_bucket_level_access = true
}
```

### State Locking

GCS provides built-in state locking via object metadata. When one `terraform apply` is running,
another user attempting to apply will see:

```
Error: Error locking state: Error acquiring the state lock
Lock Info:
  ID:        1234567890
  Path:      gs://my-project-terraform-state/gke/dev/default.tflock
  Operation: OperationTypeApply
  Who:       user@laptop
  Created:   2024-01-15 10:30:00 UTC
```

### Accessing Remote State

One Terraform configuration can read another's state:

```hcl
data "terraform_remote_state" "networking" {
  backend = "gcs"
  config = {
    bucket = "my-project-terraform-state"
    prefix = "networking/prod"
  }
}

# Use outputs from the networking state
resource "google_container_cluster" "primary" {
  network    = data.terraform_remote_state.networking.outputs.vpc_id
  subnetwork = data.terraform_remote_state.networking.outputs.gke_subnet_id
}
```

---

## Terraform Workflow

### The Core Commands

```bash
# 1. Initialize: download providers, configure backend
terraform init

# 2. Validate: check syntax and internal consistency
terraform validate

# 3. Plan: preview changes without applying
terraform plan -out=tfplan

# 4. Apply: execute the plan
terraform apply tfplan

# 5. Destroy: tear down all managed resources
terraform destroy
```

### A Typical Development Cycle

```bash
# Format code
terraform fmt -recursive

# Validate
terraform validate

# Plan with variable file
terraform plan \
  -var-file="environments/dev/terraform.tfvars" \
  -out=tfplan

# Review the plan output carefully, then apply
terraform apply tfplan
```

### Targeting Specific Resources

```bash
# Plan only for a specific resource
terraform plan -target=module.gke

# Apply only the VPC (useful during development)
terraform apply -target=google_compute_network.main

# Destroy a specific resource
terraform destroy -target=google_container_node_pool.spot
```

---

## GCP-Specific Concepts

### Projects

In GCP, every resource lives inside a project. The project is the boundary for billing, IAM, and API enablement:

```hcl
# Enable required APIs before creating resources
resource "google_project_service" "apis" {
  for_each = toset([
    "container.googleapis.com",           # GKE
    "compute.googleapis.com",             # Compute Engine (VPC, etc.)
    "iam.googleapis.com",                 # IAM
    "cloudresourcemanager.googleapis.com", # Resource Manager
    "servicenetworking.googleapis.com",   # VPC peering for private services
    "logging.googleapis.com",             # Cloud Logging
    "monitoring.googleapis.com",          # Cloud Monitoring
  ])

  project = var.project_id
  service = each.value

  disable_dependent_services = false
  disable_on_destroy         = false
}
```

### Regions and Zones

GCP has 40+ regions, each with 2-4 zones. For GKE:

- **Regional cluster**: Control plane replicated across 3 zones. Nodes can be in all zones.
- **Zonal cluster**: Control plane in a single zone. Lower cost but no HA for the control plane.

```hcl
# Regional cluster (recommended for production)
resource "google_container_cluster" "regional" {
  name     = "regional-cluster"
  location = "us-central1"  # Region = regional cluster
}

# Zonal cluster (for dev/test)
resource "google_container_cluster" "zonal" {
  name     = "zonal-cluster"
  location = "us-central1-a"  # Zone = zonal cluster
}
```

### Labels

Labels are key-value pairs attached to resources for organization, filtering, and cost allocation:

```hcl
resource "google_container_cluster" "primary" {
  name = "primary"
  # ...

  resource_labels = {
    environment = "production"
    team        = "platform"
    cost_center = "engineering"
    managed_by  = "terraform"
  }
}
```

Labels appear in billing exports, allowing you to track costs per team, environment, or application.

---

## Summary

This document covered the foundational Terraform concepts needed for GCP work:

| Concept | GCP Relevance |
|---------|---------------|
| Providers | `google` and `google-beta` for GA and preview features |
| Resources | Map to GCP API objects (VPCs, clusters, IAM bindings) |
| Data Sources | Read existing GCP resources without managing them |
| Variables | Parameterize configurations per environment |
| State | Store in GCS with built-in locking |
| Workflow | init, plan, apply with var-files per environment |

Next: [02-internals.md](./02-internals.md) - How Terraform works under the hood.
