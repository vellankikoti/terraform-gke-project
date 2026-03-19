# How Terraform Works Under the Hood

## Table of Contents
1. [Provider Architecture](#provider-architecture)
2. [The Google Provider Plugin](#the-google-provider-plugin)
3. [State File Internals](#state-file-internals)
4. [GCS Backend Deep Dive](#gcs-backend-deep-dive)
5. [Dependency Graph](#dependency-graph)
6. [Resource Addressing](#resource-addressing)
7. [Plan Algorithm](#plan-algorithm)
8. [Refresh Behavior](#refresh-behavior)
9. [Locking with GCS](#locking-with-gcs)
10. [Terraform Core vs Providers](#terraform-core-vs-providers)

---

## Provider Architecture

Terraform uses a plugin-based architecture. The core binary (`terraform`) handles CLI commands,
state management, and the dependency graph. Providers handle all interaction with external APIs.

### How Plugins Work

When you run `terraform init`, Terraform:

1. Reads the `required_providers` block.
2. Downloads the provider binary from the Terraform Registry (or a mirror).
3. Stores it in `.terraform/providers/`.
4. Verifies the checksum against `.terraform.lock.hcl`.

```
.terraform/
  providers/
    registry.terraform.io/
      hashicorp/
        google/
          5.10.0/
            darwin_arm64/
              terraform-provider-google_v5.10.0_x5
        google-beta/
          5.10.0/
            darwin_arm64/
              terraform-provider-google-beta_v5.10.0_x5
```

### Provider Communication Protocol

Terraform Core and providers communicate over gRPC using the Terraform Plugin Protocol.
The protocol has gone through several versions:

- **Protocol v5**: Used by most current providers, built with `terraform-plugin-sdk`.
- **Protocol v6**: Newer protocol, built with `terraform-plugin-framework`. The Google provider
  is gradually migrating resources to this framework.

The flow for each resource operation:

```
Terraform Core                         Google Provider Plugin
     |                                        |
     |--- gRPC: PlanResourceChange() -------->|
     |                                        |--- Compute diff
     |<-- Planned state -----------------------|
     |                                        |
     |--- gRPC: ApplyResourceChange() ------->|
     |                                        |--- Call GCP API
     |                                        |--- Poll for completion
     |<-- New state ---------------------------|
```

---

## The Google Provider Plugin

### How It Maps to GCP APIs

Each Terraform resource in the Google provider corresponds to one GCP API resource. For example:

| Terraform Resource | GCP API | REST Endpoint |
|---|---|---|
| `google_container_cluster` | GKE API | `container.googleapis.com/v1/projects/{project}/locations/{location}/clusters` |
| `google_compute_network` | Compute API | `compute.googleapis.com/v1/projects/{project}/global/networks` |
| `google_compute_subnetwork` | Compute API | `compute.googleapis.com/v1/projects/{project}/regions/{region}/subnetworks` |
| `google_service_account` | IAM API | `iam.googleapis.com/v1/projects/{project}/serviceAccounts` |

### API Polling and Timeouts

GCP APIs are asynchronous. When you create a GKE cluster, the API returns an operation ID.
The provider then polls for completion:

```hcl
resource "google_container_cluster" "primary" {
  name = "primary"
  # ...

  timeouts {
    create = "45m"  # GKE cluster creation can take 10-15 minutes
    update = "60m"  # Node pool updates can be slow
    delete = "30m"
  }
}
```

Internally, the provider runs a polling loop:

```
1. POST /clusters -> returns Operation{name: "operation-12345", status: "RUNNING"}
2. GET /operations/operation-12345 -> status: "RUNNING"
   ... wait 10 seconds ...
3. GET /operations/operation-12345 -> status: "RUNNING"
   ... wait 10 seconds ...
4. GET /operations/operation-12345 -> status: "DONE"
5. GET /clusters/primary -> returns full cluster state
```

### Eventual Consistency

GCP APIs can exhibit eventual consistency. The Google provider handles this by:

- Adding retry logic with exponential backoff for 409 (conflict) and 429 (rate limit) errors.
- Using `errorRetryPredicates` to retry on specific error messages.
- Implementing `PollRead` to verify the resource exists after creation.

---

## State File Internals

The state file is Terraform's source of truth about what exists in the real world. Understanding
its structure is crucial for debugging.

### State File Structure

```json
{
  "version": 4,
  "terraform_version": "1.7.0",
  "serial": 42,
  "lineage": "a1b2c3d4-e5f6-7890-abcd-ef1234567890",
  "outputs": {
    "cluster_endpoint": {
      "value": "35.192.0.1",
      "type": "string",
      "sensitive": true
    }
  },
  "resources": [
    {
      "module": "module.gke",
      "mode": "managed",
      "type": "google_container_cluster",
      "name": "primary",
      "provider": "provider[\"registry.terraform.io/hashicorp/google\"]",
      "instances": [
        {
          "schema_version": 2,
          "attributes": {
            "name": "my-gke-cluster",
            "location": "us-central1",
            "endpoint": "35.192.0.1",
            "master_auth": [
              {
                "cluster_ca_certificate": "LS0tLS1CRUdJTi..."
              }
            ],
            "node_pool": [],
            "network": "projects/my-project/global/networks/main-vpc",
            "subnetwork": "projects/my-project/regions/us-central1/subnetworks/gke-subnet"
          },
          "sensitive_attributes": [
            [{ "type": "get_attr", "value": "endpoint" }],
            [{ "type": "get_attr", "value": "master_auth" }]
          ],
          "dependencies": [
            "module.vpc.google_compute_network.main",
            "module.vpc.google_compute_subnetwork.gke"
          ]
        }
      ]
    }
  ]
}
```

### Key Fields

- **version**: State file format version (currently 4).
- **serial**: Incremented on every state change. Used for conflict detection.
- **lineage**: UUID that identifies this state. Prevents accidentally applying one state to another.
- **resources[].instances[].dependencies**: Explicit dependency list used during destroy ordering.
- **sensitive_attributes**: Marks which attributes should be redacted in CLI output.

### State Operations

```bash
# List all resources in state
terraform state list

# Show details of a specific resource
terraform state show module.gke.google_container_cluster.primary

# Move a resource (rename without recreating)
terraform state mv \
  module.gke.google_container_cluster.old_name \
  module.gke.google_container_cluster.new_name

# Remove a resource from state (without destroying it)
terraform state rm module.gke.google_container_node_pool.legacy

# Import an existing GCP resource into state
terraform import \
  module.gke.google_container_cluster.primary \
  projects/my-project/locations/us-central1/clusters/my-cluster

# Pull remote state to local file
terraform state pull > state.json

# Push local state to remote backend
terraform state push state.json
```

---

## GCS Backend Deep Dive

### How GCS Backend Works

When configured with a GCS backend, Terraform stores three objects in the bucket:

```
gs://my-project-terraform-state/
  gke/dev/
    default.tfstate          # The actual state file
    default.tflock           # Lock file (only exists during operations)
```

### Backend Configuration

```hcl
terraform {
  backend "gcs" {
    bucket = "my-project-terraform-state"
    prefix = "gke/dev"

    # Optional: use a specific service account for state access
    impersonate_service_account = "terraform-state@my-project.iam.gserviceaccount.com"
  }
}
```

### State Versioning

GCS object versioning keeps previous state versions. If a state file becomes corrupt,
you can restore a previous version:

```bash
# List all versions of the state file
gsutil ls -la gs://my-project-terraform-state/gke/dev/default.tfstate

# Copy a specific version
gsutil cp \
  gs://my-project-terraform-state/gke/dev/default.tfstate#1234567890 \
  recovered-state.json

# Push the recovered state
terraform state push recovered-state.json
```

### IAM for State Access

The service account or user running Terraform needs these permissions on the state bucket:

```hcl
resource "google_storage_bucket_iam_member" "terraform_state" {
  bucket = google_storage_bucket.terraform_state.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:terraform@my-project.iam.gserviceaccount.com"
}
```

---

## Dependency Graph

Terraform builds a Directed Acyclic Graph (DAG) of all resources and their dependencies.
This graph determines the order of operations.

### Implicit Dependencies

Terraform automatically detects dependencies when one resource references another:

```hcl
resource "google_compute_network" "main" {
  name = "main-vpc"
}

# Implicit dependency: this subnet references the network
resource "google_compute_subnetwork" "gke" {
  network = google_compute_network.main.id  # <-- creates dependency edge
}

# Implicit dependency: cluster references the subnet
resource "google_container_cluster" "primary" {
  network    = google_compute_network.main.id
  subnetwork = google_compute_subnetwork.gke.id
}
```

This creates the graph:

```
google_compute_network.main
         |
         v
google_compute_subnetwork.gke
         |
         v
google_container_cluster.primary
```

### Explicit Dependencies

Sometimes dependencies are not visible in the configuration:

```hcl
resource "google_project_service" "container" {
  service = "container.googleapis.com"
}

resource "google_container_cluster" "primary" {
  # The cluster API call will fail if the API is not enabled,
  # but there is no attribute reference to create an implicit dependency.
  depends_on = [google_project_service.container]

  name     = "primary"
  location = var.region
}
```

### Parallelism

Terraform processes independent resources in parallel. The default parallelism is 10:

```bash
# Increase parallelism for faster applies (be cautious with GCP API quotas)
terraform apply -parallelism=20

# Decrease parallelism if hitting rate limits
terraform apply -parallelism=2
```

### Visualizing the Graph

```bash
# Generate a DOT format graph
terraform graph | dot -Tpng > graph.png

# Or use a targeted graph
terraform graph -type=plan | dot -Tpng > plan-graph.png
```

---

## Resource Addressing

Every resource in Terraform has a unique address used for targeting, state operations, and references.

### Address Format

```
# Root module resource
google_compute_network.main

# Resource in a child module
module.vpc.google_compute_network.main

# Nested modules
module.infrastructure.module.vpc.google_compute_network.main

# Indexed resources (count)
google_compute_firewall.rules[0]
google_compute_firewall.rules[1]

# Keyed resources (for_each)
google_container_node_pool.pools["general"]
google_container_node_pool.pools["spot-compute"]

# Data sources
data.google_compute_network.existing
data.google_client_config.default
```

### Using Addresses

```bash
# Target a specific resource during plan/apply
terraform plan -target='module.gke.google_container_cluster.primary'

# Target all resources in a module
terraform plan -target='module.gke'

# Remove from state
terraform state rm 'module.gke.google_container_node_pool.pools["legacy"]'

# Import with address
terraform import 'module.vpc.google_compute_network.main' 'projects/my-proj/global/networks/main'
```

---

## Plan Algorithm

When you run `terraform plan`, Terraform executes a multi-step algorithm:

### Step 1: Load Configuration

Parse all `.tf` files in the current directory, resolve modules, and build the configuration tree.

### Step 2: Refresh State (unless -refresh=false)

For each resource in state, query the GCP API to get the current real-world state.
This detects drift (manual changes made outside Terraform).

### Step 3: Diff Calculation

For each resource, compare three things:

```
Configuration (what you want)
     |
     v
  [DIFF ENGINE]  <---- Prior State (what Terraform last recorded)
     |
     v
Planned Changes
```

The diff engine produces one of these actions per resource:

| Action | Symbol | Meaning |
|--------|--------|---------|
| Create | `+` | Resource exists in config but not in state |
| Destroy | `-` | Resource exists in state but not in config |
| Update in-place | `~` | Resource exists in both, some attributes changed |
| Destroy and recreate | `-/+` | A "ForceNew" attribute changed |
| Read | `<=` | Data source to be read during apply |

### Step 4: Validation

Check that the plan is valid:
- No circular dependencies.
- All required attributes are present.
- Provider-level validation passes.

### ForceNew: The Most Important Concept

Some GCP resource attributes cannot be updated in-place. Changing them forces Terraform
to destroy and recreate the resource:

```hcl
resource "google_container_cluster" "primary" {
  name     = "my-cluster"    # ForceNew! Changing this destroys the cluster.
  location = "us-central1"   # ForceNew! Cannot move a cluster.
  network  = "my-vpc"        # ForceNew! Cannot change the VPC.

  # These CAN be updated in-place:
  min_master_version = "1.28.5-gke.1200"
  resource_labels    = { env = "prod" }
}
```

Always review `terraform plan` output for `# forces replacement` annotations.

---

## Refresh Behavior

### What Refresh Does

Refresh queries every resource in state against the real GCP API to detect drift:

```bash
# Refresh only (update state, no plan)
terraform refresh

# Plan with refresh (default)
terraform plan

# Plan without refresh (faster but may miss drift)
terraform plan -refresh=false
```

### When to Skip Refresh

For large infrastructure (hundreds of resources), refresh can be slow because it makes
one API call per resource. Consider:

```bash
# Skip refresh during development iterations
terraform plan -refresh=false -target=module.gke

# Or use refresh-only mode to just detect drift
terraform plan -refresh-only
terraform apply -refresh-only  # Updates state without changing infrastructure
```

### Drift Detection

When refresh finds that real-world state differs from Terraform state:

```
# google_container_cluster.primary has been changed outside of Terraform

~ resource "google_container_cluster" "primary" {
    ~ node_version = "1.27.8-gke.1067004" -> "1.28.3-gke.1286000"
      # (this was changed by GKE auto-upgrade)
  }
```

---

## Locking with GCS

### How Locking Works

When Terraform starts a state-modifying operation (plan, apply, destroy), it creates
a lock file in GCS:

```
gs://my-project-terraform-state/gke/dev/default.tflock
```

The lock file contains:

```json
{
  "ID": "a1b2c3d4-e5f6-7890-abcd-ef1234567890",
  "Operation": "OperationTypeApply",
  "Info": "",
  "Who": "user@hostname",
  "Version": "1.7.0",
  "Created": "2024-01-15T10:30:00.000Z",
  "Path": "gs://my-project-terraform-state/gke/dev/default.tflock"
}
```

### Lock Contention

If another user tries to run Terraform while the lock is held:

```
Error: Error acquiring the state lock

Terraform acquires a state lock to protect the state from being written
by multiple users at the same time. Please resolve the issue above and try
again. For most commands, you can disable locking with the "-lock=false"
flag, but this is not recommended.
```

### Breaking a Stale Lock

If a Terraform process crashes or is killed, the lock may remain. To force-unlock:

```bash
# Get the lock ID from the error message
terraform force-unlock a1b2c3d4-e5f6-7890-abcd-ef1234567890
```

Never use `force-unlock` unless you are certain no other Terraform process is running.
A stale lock from a crashed process is the only valid use case.

---

## Terraform Core vs Providers

### Separation of Concerns

```
+--------------------------------------------------+
|                  Terraform Core                    |
|                                                    |
|  - CLI interface                                   |
|  - Configuration parsing (HCL)                     |
|  - State management                                |
|  - Dependency graph construction                   |
|  - Plan/Apply orchestration                        |
|  - Variable/Output processing                      |
|  - Module loading                                  |
|  - Backend operations                              |
+--------------------------------------------------+
                    |  gRPC  |
+--------------------------------------------------+
|               Google Provider Plugin               |
|                                                    |
|  - GCP API authentication                          |
|  - Resource CRUD operations                        |
|  - Schema definitions (what attributes exist)      |
|  - Diff customization (ForceNew decisions)         |
|  - Import logic                                    |
|  - Validation rules                                |
|  - Error handling and retries                      |
+--------------------------------------------------+
                    |  HTTPS |
+--------------------------------------------------+
|              Google Cloud Platform APIs             |
|                                                    |
|  - container.googleapis.com (GKE)                  |
|  - compute.googleapis.com (VPC, firewall, etc.)    |
|  - iam.googleapis.com (IAM)                        |
|  - storage.googleapis.com (GCS)                    |
+--------------------------------------------------+
```

### Version Independence

Terraform Core and providers are versioned independently. You can upgrade the Google provider
without upgrading Terraform Core, and vice versa:

```hcl
terraform {
  required_version = ">= 1.5.0, < 2.0.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.10"  # Allows 5.10.x, 5.11.x, etc. but not 6.0
    }
  }
}
```

### The Lock File

`.terraform.lock.hcl` records the exact provider versions and checksums:

```hcl
provider "registry.terraform.io/hashicorp/google" {
  version     = "5.10.0"
  constraints = "~> 5.10"
  hashes = [
    "h1:abc123...",
    "zh:def456...",
  ]
}
```

This file should be committed to version control. It ensures all team members and CI/CD
pipelines use identical provider versions.

---

## Summary

Understanding Terraform internals helps you debug issues, optimize performance, and make
informed architectural decisions:

| Internal Concept | Why It Matters |
|-----------------|----------------|
| Provider protocol | Understanding gRPC calls helps debug timeouts and API errors |
| State file structure | Enables manual state surgery when needed |
| Dependency graph | Explains creation/destruction ordering |
| Plan algorithm | Helps predict what Terraform will do before applying |
| Refresh behavior | Performance optimization for large stacks |
| GCS locking | Prevents concurrent state corruption in team environments |

Next: [03-project-structure.md](./03-project-structure.md) - Module Design Patterns.
