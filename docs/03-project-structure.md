# Module Design Patterns for GCP

## Table of Contents
1. [Project Layout Overview](#project-layout-overview)
2. [Module Composition for GCP](#module-composition-for-gcp)
3. [The Root Module Pattern](#the-root-module-pattern)
4. [Child Module Design](#child-module-design)
5. [Environment Separation](#environment-separation)
6. [Variable Inheritance](#variable-inheritance)
7. [Module Versioning](#module-versioning)
8. [Common Anti-Patterns](#common-anti-patterns)
9. [Recommended Directory Structure](#recommended-directory-structure)
10. [Working with Terraform Workspaces](#working-with-terraform-workspaces)

---

## Project Layout Overview

This GKE project follows a modular design where each infrastructure concern is isolated
into its own module. The top-level structure is:

```
terraform-gke-project/
  terraform/
    bootstrap/              # One-time setup (state bucket, APIs)
      main.tf
    modules/                # Reusable building blocks
      vpc/
      gke/
      iam/
      addons/
        ingress-nginx/
        cert-manager/
        prometheus/
        grafana/
        external-dns/
        cluster-autoscaler/
        metrics-server/
        pd-csi-driver/
        filestore-csi-driver/
        gke-managed-certs/
        otel-collector/
    environments/           # Environment-specific compositions
      dev/
        main.tf
        variables.tf
        outputs.tf
        terraform.tfvars.example
      staging/
      prod/
    examples/               # Usage examples and demos
      simple-app-deployment/
      spot-instances/
      multi-team-rbac/
  scripts/                  # Helper scripts
  docs/                     # Documentation (you are here)
```

### Design Principles

1. **Modules are generic**: They accept parameters and produce outputs. They contain no hard-coded values.
2. **Environments are specific**: They compose modules with concrete values for each environment.
3. **State is isolated**: Each environment has its own state file in GCS.
4. **Dependencies flow downward**: Environments depend on modules, never the reverse.

---

## Module Composition for GCP

### What is Module Composition?

Module composition is the practice of building complex infrastructure by combining simple,
single-purpose modules. Rather than one monolithic configuration, you create small modules
that do one thing well and compose them in your environment configurations.

### Composition in This Project

```hcl
# environments/prod/main.tf

# Layer 1: Networking
module "vpc" {
  source = "../../modules/vpc"

  project_id   = var.project_id
  region       = var.region
  environment  = "prod"
  pod_cidr     = "10.4.0.0/14"
  service_cidr = "10.8.0.0/20"
}

# Layer 2: Compute (depends on networking)
module "gke" {
  source = "../../modules/gke"

  project_id   = var.project_id
  region       = var.region
  environment  = "prod"
  network_id   = module.vpc.network_id
  subnet_id    = module.vpc.subnet_id
  pod_range    = module.vpc.pod_range_name
  service_range = module.vpc.service_range_name
}

# Layer 3: Identity (depends on compute)
module "iam" {
  source = "../../modules/iam"

  project_id   = var.project_id
  cluster_name = module.gke.cluster_name
}

# Layer 4: Cluster addons (depends on compute)
module "ingress_nginx" {
  source = "../../modules/addons/ingress-nginx"

  cluster_endpoint       = module.gke.cluster_endpoint
  cluster_ca_certificate = module.gke.cluster_ca_certificate
}
```

### Dependency Flow

```
                    +----------+
                    |   VPC    |
                    +----+-----+
                         |
              +----------+----------+
              |                     |
         +----+-----+        +-----+----+
         |   GKE    |        | Cloud    |
         |  Cluster |        | NAT     |
         +----+-----+        +---------+
              |
    +---------+---------+
    |         |         |
+---+---+ +--+--+ +---+---+
|  IAM  | | Helm| | Addons|
+-------+ +-----+ +-------+
```

---

## The Root Module Pattern

### What is a Root Module?

The root module is the directory where you run `terraform apply`. In this project,
root modules live in `environments/`:

```
environments/dev/     <- root module for dev
environments/staging/ <- root module for staging
environments/prod/    <- root module for prod
```

### Root Module Structure

Every root module follows the same pattern:

```hcl
# main.tf - Module composition
# This is where you wire modules together.

terraform {
  required_version = ">= 1.5.0"

  backend "gcs" {
    bucket = "my-project-terraform-state"
    prefix = "gke/dev"    # Unique per environment
  }

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "~> 5.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.12"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.25"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}
```

```hcl
# variables.tf - Input parameters for this environment
variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-central1"
}

variable "environment" {
  description = "Environment name"
  type        = string
}
```

```hcl
# outputs.tf - Values exported from this environment
output "cluster_name" {
  description = "Name of the GKE cluster"
  value       = module.gke.cluster_name
}

output "cluster_endpoint" {
  description = "GKE cluster endpoint"
  value       = module.gke.cluster_endpoint
  sensitive   = true
}
```

```hcl
# terraform.tfvars.example - Template for actual values
# Copy to terraform.tfvars and fill in:
# project_id  = "my-gcp-project-id"
# region      = "us-central1"
# environment = "dev"
```

---

## Child Module Design

### Module Interface Contract

Every child module should have a clear contract defined by its variables and outputs:

```hcl
# modules/vpc/variables.tf

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
}

variable "environment" {
  description = "Environment name, used in resource naming"
  type        = string
}

variable "network_name" {
  description = "Override the VPC network name"
  type        = string
  default     = ""  # Empty means auto-generate
}

variable "subnet_cidr" {
  description = "Primary CIDR range for the subnet"
  type        = string
  default     = "10.0.0.0/20"
}

variable "pod_cidr" {
  description = "Secondary CIDR range for GKE pods"
  type        = string
  default     = "10.4.0.0/14"
}

variable "service_cidr" {
  description = "Secondary CIDR range for GKE services"
  type        = string
  default     = "10.8.0.0/20"
}
```

```hcl
# modules/vpc/outputs.tf

output "network_id" {
  description = "The VPC network ID"
  value       = google_compute_network.main.id
}

output "network_name" {
  description = "The VPC network name"
  value       = google_compute_network.main.name
}

output "subnet_id" {
  description = "The subnet ID"
  value       = google_compute_subnetwork.gke.id
}

output "pod_range_name" {
  description = "Name of the secondary range for pods"
  value       = google_compute_subnetwork.gke.secondary_ip_range[0].range_name
}

output "service_range_name" {
  description = "Name of the secondary range for services"
  value       = google_compute_subnetwork.gke.secondary_ip_range[1].range_name
}
```

### Module Implementation

```hcl
# modules/vpc/main.tf

locals {
  network_name = var.network_name != "" ? var.network_name : "${var.project_id}-${var.environment}-vpc"
  subnet_name  = "${local.network_name}-gke-subnet"
}

resource "google_compute_network" "main" {
  name                    = local.network_name
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"

  # Do not destroy the network if it still has subnetworks
  # (Terraform will error, but this makes the intent clear)
}

resource "google_compute_subnetwork" "gke" {
  name          = local.subnet_name
  ip_cidr_range = var.subnet_cidr
  region        = var.region
  network       = google_compute_network.main.id

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pod_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.service_cidr
  }

  private_ip_google_access = true

  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_router" "router" {
  name    = "${local.network_name}-router"
  region  = var.region
  network = google_compute_network.main.id
}

resource "google_compute_router_nat" "nat" {
  name   = "${local.network_name}-nat"
  router = google_compute_router.router.name
  region = var.region

  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"

  log_config {
    enable = true
    filter = "ERRORS_ONLY"
  }
}
```

### Module Encapsulation Rules

1. **No provider blocks in modules**: Providers are configured in the root module and inherited.
2. **No backend blocks in modules**: Only root modules configure backends.
3. **No hard-coded values**: Everything configurable goes through variables.
4. **Meaningful defaults**: Provide sensible defaults where possible.
5. **Comprehensive outputs**: Export everything downstream modules might need.

---

## Environment Separation

### Strategy: Separate Directories

Each environment gets its own directory with its own state file:

```
environments/
  dev/
    main.tf             # Same module calls, different values
    variables.tf
    outputs.tf
    terraform.tfvars    # Dev-specific values (not in git)
  staging/
    main.tf
    variables.tf
    outputs.tf
    terraform.tfvars
  prod/
    main.tf
    variables.tf
    outputs.tf
    terraform.tfvars
```

### Environment Differences

Environments differ in scale, security, and cost:

```hcl
# dev/terraform.tfvars
project_id  = "mycompany-dev"
region      = "us-central1"
environment = "dev"

# Smaller, cheaper
node_pools = {
  general = {
    machine_type = "e2-medium"
    min_count    = 1
    max_count    = 3
    disk_size_gb = 50
    spot         = true
  }
}

# Less restrictive
enable_private_cluster        = false
master_authorized_cidr_blocks = ["0.0.0.0/0"]
```

```hcl
# prod/terraform.tfvars
project_id  = "mycompany-prod"
region      = "us-central1"
environment = "prod"

# Larger, production-grade
node_pools = {
  general = {
    machine_type = "n2-standard-4"
    min_count    = 3
    max_count    = 20
    disk_size_gb = 100
    spot         = false
  }
  spot-compute = {
    machine_type = "n2-standard-8"
    min_count    = 0
    max_count    = 50
    disk_size_gb = 100
    spot         = true
    taints = [{
      key    = "cloud.google.com/gke-spot"
      value  = "true"
      effect = "NO_SCHEDULE"
    }]
  }
}

# Locked down
enable_private_cluster = true
master_authorized_cidr_blocks = [
  "10.0.0.0/8",       # Internal
  "35.192.0.0/12",    # Cloud Build
]
```

### State Isolation

Each environment has a unique GCS prefix:

```hcl
# dev/main.tf
terraform {
  backend "gcs" {
    bucket = "mycompany-terraform-state"
    prefix = "gke/dev"
  }
}

# staging/main.tf
terraform {
  backend "gcs" {
    bucket = "mycompany-terraform-state"
    prefix = "gke/staging"
  }
}

# prod/main.tf
terraform {
  backend "gcs" {
    bucket = "mycompany-terraform-state"
    prefix = "gke/prod"
  }
}
```

---

## Variable Inheritance

### The Flow of Variables

```
terraform.tfvars          (concrete values)
       |
       v
environment/variables.tf  (declarations + defaults)
       |
       v
module call arguments     (passed to child modules)
       |
       v
module/variables.tf       (module input declarations)
       |
       v
module/main.tf            (used in resource configs)
       |
       v
module/outputs.tf         (exported to parent)
       |
       v
environment/outputs.tf    (exported to users/other states)
```

### Using Variable Validation

```hcl
variable "machine_type" {
  description = "GCE machine type for nodes"
  type        = string
  default     = "e2-standard-4"

  validation {
    condition     = can(regex("^(e2|n2|n2d|c2|c2d|m2|a2)-", var.machine_type))
    error_message = "Machine type must be a valid GCE machine type family (e2, n2, n2d, c2, c2d, m2, a2)."
  }
}

variable "disk_size_gb" {
  description = "Boot disk size in GB"
  type        = number
  default     = 100

  validation {
    condition     = var.disk_size_gb >= 30 && var.disk_size_gb <= 65536
    error_message = "Disk size must be between 30 and 65536 GB."
  }
}

variable "release_channel" {
  description = "GKE release channel"
  type        = string
  default     = "REGULAR"

  validation {
    condition     = contains(["RAPID", "REGULAR", "STABLE", "UNSPECIFIED"], var.release_channel)
    error_message = "Release channel must be RAPID, REGULAR, STABLE, or UNSPECIFIED."
  }
}
```

### Sensitive Variables

```hcl
variable "database_password" {
  description = "Database password for the application"
  type        = string
  sensitive   = true  # Redacted in plan/apply output
}
```

---

## Module Versioning

### Local Modules (This Project)

Local modules use relative paths and are versioned with the repository:

```hcl
module "vpc" {
  source = "../../modules/vpc"
}
```

### Remote Modules (Registry)

For shared modules across teams, use the Terraform Registry or GCS:

```hcl
# From Terraform Registry
module "gke" {
  source  = "terraform-google-modules/kubernetes-engine/google"
  version = "~> 29.0"
}

# From a Git repository
module "vpc" {
  source = "git::https://github.com/mycompany/terraform-modules.git//vpc?ref=v2.1.0"
}

# From a GCS bucket
module "iam" {
  source = "gcs::https://www.googleapis.com/storage/v1/modules/iam/v1.0.0.zip"
}
```

---

## Common Anti-Patterns

### Anti-Pattern 1: God Module

```hcl
# BAD: One module that creates everything
module "everything" {
  source = "../../modules/everything"
  # 50+ variables...
}
```

Split into focused modules (vpc, gke, iam, addons).

### Anti-Pattern 2: Hard-Coded Values in Modules

```hcl
# BAD: Module with hard-coded project
resource "google_compute_network" "main" {
  project = "my-specific-project"  # Should be a variable
  name    = "production-vpc"       # Should be computed from variables
}
```

### Anti-Pattern 3: Circular Dependencies

```hcl
# BAD: Module A depends on Module B, which depends on Module A
module "a" {
  source = "./module-a"
  b_output = module.b.some_value  # Circular!
}

module "b" {
  source = "./module-b"
  a_output = module.a.some_value  # Circular!
}
```

### Anti-Pattern 4: State Sharing via Data Sources

```hcl
# FRAGILE: Reading other team's state
data "terraform_remote_state" "other_team" {
  backend = "gcs"
  config = {
    bucket = "other-team-state"   # You depend on their bucket structure
    prefix = "their/state/path"   # You depend on their prefix naming
  }
}
```

Prefer explicit outputs passed through module calls or use a service catalog.

---

## Recommended Directory Structure

For a production GKE project:

```
terraform-gke-project/
  terraform/
    bootstrap/                    # Run once, manually
      main.tf                     # State bucket, API enablement
    modules/
      vpc/                        # VPC, subnets, NAT, firewall
        main.tf
        variables.tf
        outputs.tf
      gke/                        # GKE cluster and node pools
        main.tf
        variables.tf
        outputs.tf
      iam/                        # Service accounts, IAM bindings
        main.tf
        variables.tf
        outputs.tf
      addons/                     # Helm charts deployed to the cluster
        ingress-nginx/
        cert-manager/
        external-dns/
        prometheus/
        grafana/
    environments/
      dev/
      staging/
      prod/
    examples/                     # Self-contained examples
  scripts/
    setup.sh                      # Initial setup automation
    validate-all.sh               # Validate all environments
    cost-estimate.sh              # Infracost integration
  docs/                           # Learning documentation
  .github/
    workflows/
      terraform.yml               # CI/CD pipeline
  Makefile                        # Developer workflow shortcuts
  .pre-commit-config.yaml         # Pre-commit hooks
  .gitignore
  README.md
```

---

## Working with Terraform Workspaces

### Workspaces vs Directories

Terraform workspaces provide an alternative to separate directories for environment isolation.
However, this project uses the directory approach because:

1. **Clarity**: Each environment is visually distinct.
2. **Different backends**: Each environment can use a different GCS prefix.
3. **Different providers**: Prod might use a different GCP project.
4. **Independent state**: No risk of accidentally applying dev config to prod.

If you do use workspaces:

```bash
# Create and switch to a workspace
terraform workspace new dev
terraform workspace new staging
terraform workspace new prod

# Switch workspace
terraform workspace select prod

# Use in configuration
resource "google_container_cluster" "primary" {
  name = "gke-${terraform.workspace}"
}
```

### When Workspaces Make Sense

- Identical infrastructure across environments (only scale differs).
- Single team managing all environments.
- Simple projects with few resources.

### When Directories Make Sense (This Project)

- Different security postures per environment.
- Different teams managing different environments.
- Complex projects with many modules and environment-specific configurations.
- Need for independent plan/apply cycles.

---

## Summary

| Pattern | When to Use |
|---------|-------------|
| Module composition | Always -- break infrastructure into focused modules |
| Directory-based environments | Production projects with multiple environments |
| Variable validation | Prevent invalid configurations at plan time |
| Local modules | Project-specific infrastructure components |
| Registry modules | Shared components across teams or organizations |
| Workspace isolation | Simple projects with identical environments |

Next: [04-gke-production.md](./04-gke-production.md) - GKE Architecture Deep Dive.
