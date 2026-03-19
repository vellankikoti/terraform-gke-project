# GKE Architecture Deep Dive

## Table of Contents
1. [GKE Overview](#gke-overview)
2. [VPC-Native Clusters (Alias IP)](#vpc-native-clusters-alias-ip)
3. [Secondary IP Ranges for Pods and Services](#secondary-ip-ranges-for-pods-and-services)
4. [Workload Identity](#workload-identity)
5. [Private Clusters](#private-clusters)
6. [Master Authorized Networks](#master-authorized-networks)
7. [Release Channels](#release-channels)
8. [Dataplane V2 (eBPF-based Networking)](#dataplane-v2-ebpf-based-networking)
9. [Shielded GKE Nodes](#shielded-gke-nodes)
10. [Binary Authorization](#binary-authorization)
11. [Node Auto-Provisioning (NAP)](#node-auto-provisioning-nap)
12. [Multi-Zonal vs Regional Clusters](#multi-zonal-vs-regional-clusters)
13. [GKE Autopilot vs Standard](#gke-autopilot-vs-standard)
14. [Complete Production Cluster Configuration](#complete-production-cluster-configuration)

---

## GKE Overview

Google Kubernetes Engine (GKE) is Google Cloud's managed Kubernetes service. It handles
the control plane (API server, etcd, scheduler, controller manager) and lets you focus
on workloads. GKE offers unique features not found in other managed Kubernetes services:

- **Autopilot mode**: Fully managed nodes -- Google handles node sizing, scaling, and security.
- **Dataplane V2**: eBPF-based networking using Cilium.
- **Workload Identity**: Native pod-to-GCP-service-account mapping without key files.
- **Release channels**: Automatic version management with stability tiers.
- **GKE Enterprise**: Multi-cluster management, service mesh, policy controller.

---

## VPC-Native Clusters (Alias IP)

### What is VPC-Native?

A VPC-native cluster uses alias IP ranges on the node's network interface to assign pod IPs.
This means pods get IP addresses from the VPC's address space, making them directly routable
within the VPC without any overlay network.

### How It Works

```
Traditional (routes-based):
  Node 10.0.0.2 -----> Pod 10.244.1.5
  (GCP route: 10.244.1.0/24 via 10.0.0.2)
  Pods are NOT directly routable from other VPC resources

VPC-Native (alias IP):
  Node 10.0.0.2 -----> Pod 10.4.0.5
  (Alias IP range on the node's NIC: 10.4.0.0/24)
  Pods ARE directly routable from other VPC resources
```

### Benefits of VPC-Native

1. **Direct routing**: Pods can communicate with any VPC resource (Cloud SQL, Memorystore, etc.) without proxying through the node.
2. **VPC firewall rules**: Apply GCP firewall rules directly to pod IP ranges.
3. **Cloud NAT**: Pods can use Cloud NAT for outbound internet access.
4. **VPC peering**: Pods are reachable across VPC peering connections.
5. **Required for**: Private clusters, Workload Identity, Dataplane V2.

### Terraform Configuration

```hcl
resource "google_container_cluster" "primary" {
  name     = "primary"
  location = var.region

  # VPC-native configuration
  network    = google_compute_network.main.id
  subnetwork = google_compute_subnetwork.gke.id

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"      # Secondary range for pods
    services_secondary_range_name = "services"  # Secondary range for services
  }

  # VPC-native is the default since GKE 1.21+
  # Setting networking_mode explicitly makes the intent clear
  networking_mode = "VPC_NATIVE"
}
```

---

## Secondary IP Ranges for Pods and Services

### IP Planning

IP planning is critical for GKE. You need three CIDR ranges:

| Range | Purpose | Typical Size | Example |
|-------|---------|-------------|---------|
| Primary | Node IPs | /20 (4,096 IPs) | 10.0.0.0/20 |
| Secondary (pods) | Pod IPs | /14 (262,144 IPs) | 10.4.0.0/14 |
| Secondary (services) | ClusterIP services | /20 (4,096 IPs) | 10.8.0.0/20 |

### Why Pods Need So Many IPs

Each node reserves a /24 block (256 IPs) for pods by default. With a maximum of 110 pods
per node, you need at least 110 IPs per node, but GKE allocates a /24 for simplicity.

Calculation for a /14 pod range:
- /14 = 262,144 IPs
- /24 per node = 256 IPs per node
- Maximum nodes: 262,144 / 256 = 1,024 nodes

### Configuring Secondary Ranges

```hcl
resource "google_compute_subnetwork" "gke" {
  name          = "gke-subnet"
  ip_cidr_range = "10.0.0.0/20"   # 4,096 node IPs
  region        = var.region
  network       = google_compute_network.main.id

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = "10.4.0.0/14"   # 262,144 pod IPs
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = "10.8.0.0/20"   # 4,096 service IPs
  }

  private_ip_google_access = true  # Required for private clusters
}
```

### Maximum Pods Per Node

You can reduce the pod CIDR per node to conserve IPs:

```hcl
resource "google_container_node_pool" "general" {
  name    = "general"
  cluster = google_container_cluster.primary.id

  node_config {
    machine_type = "e2-standard-4"
  }

  # Reduce from default /24 (256 IPs) to /26 (64 IPs)
  # Allows max 32 pods per node instead of 110
  max_pods_per_node = 32
}
```

---

## Workload Identity

### What is Workload Identity?

Workload Identity is GKE's recommended way for pods to authenticate to Google Cloud APIs.
It binds a Kubernetes ServiceAccount to a GCP Service Account, allowing pods to assume
GCP permissions without storing key files.

### How It Works

```
1. Pod uses Kubernetes ServiceAccount "my-app"
2. GKE intercepts the token request
3. GKE's metadata server returns a federated token
4. The token is exchangeable for a GCP access token
5. Pod calls GCP APIs as the bound GCP Service Account
```

### Terraform Configuration

```hcl
# Step 1: Enable Workload Identity on the cluster
resource "google_container_cluster" "primary" {
  name     = "primary"
  location = var.region

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }
}

# Step 2: Enable on the node pool
resource "google_container_node_pool" "general" {
  name    = "general"
  cluster = google_container_cluster.primary.id

  node_config {
    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}

# Step 3: Create a GCP Service Account
resource "google_service_account" "app" {
  account_id   = "my-app-sa"
  display_name = "My Application Service Account"
}

# Step 4: Grant the GCP SA the needed permissions
resource "google_project_iam_member" "app_storage" {
  project = var.project_id
  role    = "roles/storage.objectViewer"
  member  = "serviceAccount:${google_service_account.app.email}"
}

# Step 5: Bind the Kubernetes SA to the GCP SA
resource "google_service_account_iam_member" "workload_identity" {
  service_account_id = google_service_account.app.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[my-namespace/my-app]"
}

# Step 6: Annotate the Kubernetes ServiceAccount
resource "kubernetes_service_account" "app" {
  metadata {
    name      = "my-app"
    namespace = "my-namespace"
    annotations = {
      "iam.gke.io/gcp-service-account" = google_service_account.app.email
    }
  }
}
```

---

## Private Clusters

### What is a Private Cluster?

A private cluster has no public IP addresses on nodes and optionally restricts access
to the control plane (master).

### Configuration Levels

```
Level 1: Private nodes only
  - Nodes have internal IPs only
  - Master still has a public endpoint
  - Nodes reach internet via Cloud NAT

Level 2: Private nodes + private master
  - Nodes have internal IPs only
  - Master has NO public endpoint
  - kubectl only works from within the VPC or via authorized networks

Level 3: Private nodes + private master + master authorized networks
  - Most restrictive
  - Only specific CIDR ranges can reach the master
```

### Terraform Configuration

```hcl
resource "google_container_cluster" "private" {
  name     = "private-cluster"
  location = var.region

  # Private cluster configuration
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false  # Set true for fully private
    master_ipv4_cidr_block  = "172.16.0.0/28"  # /28 required for master VPC peering
  }

  # Master authorized networks (who can reach the API server)
  master_authorized_networks_config {
    cidr_blocks {
      cidr_block   = "10.0.0.0/8"
      display_name = "Internal network"
    }
    cidr_blocks {
      cidr_block   = "203.0.113.0/24"
      display_name = "Office network"
    }

    # Allow GKE-managed access from Google Cloud (Cloud Shell, Cloud Build)
    gcp_public_cidrs_access_enabled = true
  }

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }
}

# Cloud NAT is REQUIRED for private nodes to pull container images
resource "google_compute_router_nat" "nat" {
  name   = "gke-nat"
  router = google_compute_router.router.name
  region = var.region

  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}
```

---

## Master Authorized Networks

Master authorized networks control which CIDR blocks can reach the Kubernetes API server:

```hcl
master_authorized_networks_config {
  # CI/CD system
  cidr_blocks {
    cidr_block   = "35.192.0.0/12"
    display_name = "Cloud Build"
  }

  # VPN gateway
  cidr_blocks {
    cidr_block   = "10.0.0.0/8"
    display_name = "VPN / internal"
  }

  # Specific developer IP (not recommended for production)
  cidr_blocks {
    cidr_block   = "203.0.113.5/32"
    display_name = "Developer laptop"
  }
}
```

---

## Release Channels

GKE release channels automatically manage Kubernetes version upgrades:

| Channel | Description | Use Case |
|---------|-------------|----------|
| RAPID | Latest features, earliest patches | Dev/test environments |
| REGULAR | 2-3 months behind RAPID | Production (most common) |
| STABLE | 2-3 months behind REGULAR | Risk-averse production |
| UNSPECIFIED | Manual version management | Special requirements |

```hcl
resource "google_container_cluster" "primary" {
  name     = "primary"
  location = var.region

  release_channel {
    channel = "REGULAR"
  }

  # With release channels, do NOT set min_master_version
  # The channel manages versions automatically

  # Maintenance window: when GKE can perform upgrades
  maintenance_policy {
    recurring_window {
      start_time = "2024-01-01T09:00:00Z"  # 9 AM UTC
      end_time   = "2024-01-01T17:00:00Z"  # 5 PM UTC
      recurrence = "FREQ=WEEKLY;BYDAY=SA,SU"  # Weekends only
    }

    # Maintenance exclusions: block upgrades during critical periods
    maintenance_exclusion {
      exclusion_name = "black-friday"
      start_time     = "2024-11-28T00:00:00Z"
      end_time       = "2024-12-02T00:00:00Z"
      exclusion_options {
        scope = "NO_UPGRADES"
      }
    }
  }
}
```

---

## Dataplane V2 (eBPF-based Networking)

### What is Dataplane V2?

Dataplane V2 replaces kube-proxy and iptables with eBPF programs running in the Linux
kernel. It is built on Cilium and provides:

- **Network Policy enforcement** (built-in, no separate CNI plugin needed).
- **Better performance**: eBPF is faster than iptables for service routing.
- **Network Policy logging**: See which policies allow or deny traffic.
- **FQDN-based network policies**: Allow traffic to external domains by name.

### Enabling Dataplane V2

```hcl
resource "google_container_cluster" "primary" {
  provider = google-beta
  name     = "primary"
  location = var.region

  # Enable Dataplane V2
  datapath_provider = "ADVANCED_DATAPATH"

  # Dataplane V2 includes network policy enforcement
  # Do NOT enable the legacy network_policy block
  # network_policy { enabled = true }  # NOT needed with Dataplane V2
}
```

### Network Policy with Dataplane V2

```yaml
# Example: Allow traffic only from frontend to backend
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: backend-allow-frontend
  namespace: production
spec:
  podSelector:
    matchLabels:
      app: backend
  policyTypes:
    - Ingress
  ingress:
    - from:
        - podSelector:
            matchLabels:
              app: frontend
      ports:
        - protocol: TCP
          port: 8080
```

---

## Shielded GKE Nodes

Shielded nodes provide verifiable integrity of the node's boot process:

```hcl
resource "google_container_node_pool" "general" {
  name    = "general"
  cluster = google_container_cluster.primary.id

  node_config {
    machine_type = "e2-standard-4"

    shielded_instance_config {
      enable_secure_boot          = true   # Prevents unsigned code at boot
      enable_integrity_monitoring = true   # Verifies boot integrity
    }

    # Container-Optimized OS (COS) with containerd
    image_type = "COS_CONTAINERD"
  }
}
```

---

## Binary Authorization

Binary Authorization ensures only trusted container images run on your cluster:

```hcl
# Enable Binary Authorization on the cluster
resource "google_container_cluster" "primary" {
  name     = "primary"
  location = var.region

  binary_authorization {
    evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
  }
}

# Create a Binary Authorization policy
resource "google_binary_authorization_policy" "policy" {
  admission_whitelist_patterns {
    name_pattern = "gcr.io/google-containers/*"
  }
  admission_whitelist_patterns {
    name_pattern = "gcr.io/${var.project_id}/*"
  }

  default_admission_rule {
    evaluation_mode  = "REQUIRE_ATTESTATION"
    enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"

    require_attestations_by = [
      google_binary_authorization_attestor.build.name
    ]
  }

  global_policy_evaluation_mode = "ENABLE"
}
```

---

## Node Auto-Provisioning (NAP)

NAP automatically creates and deletes node pools based on workload requirements:

```hcl
resource "google_container_cluster" "primary" {
  name     = "primary"
  location = var.region

  cluster_autoscaling {
    enabled = true

    # Define resource limits for auto-provisioned nodes
    resource_limits {
      resource_type = "cpu"
      minimum       = 4
      maximum       = 100
    }
    resource_limits {
      resource_type = "memory"
      minimum       = 16   # GB
      maximum       = 400  # GB
    }

    # Auto-provisioning configuration
    auto_provisioning_defaults {
      service_account = google_service_account.gke_nodes.email
      oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

      management {
        auto_repair  = true
        auto_upgrade = true
      }

      shielded_instance_config {
        enable_secure_boot          = true
        enable_integrity_monitoring = true
      }

      disk_size = 100
      disk_type = "pd-ssd"

      image_type = "COS_CONTAINERD"
    }
  }
}
```

---

## Multi-Zonal vs Regional Clusters

### Comparison

| Feature | Zonal Cluster | Regional Cluster |
|---------|--------------|-----------------|
| Control plane | Single zone | 3 zones |
| Control plane SLA | 99.5% | 99.95% |
| Control plane cost | Free | Free |
| Node distribution | Single zone (default) | 3 zones |
| Upgrade downtime | Yes (minutes) | Zero downtime |
| Use case | Dev/test | Production |

### Terraform Configuration

```hcl
# Regional cluster (recommended for production)
resource "google_container_cluster" "regional" {
  name     = "regional-cluster"
  location = "us-central1"  # A REGION creates a regional cluster

  # Optionally limit to specific zones within the region
  node_locations = [
    "us-central1-a",
    "us-central1-b",
    "us-central1-f",
  ]
}

# Zonal cluster (for dev/test)
resource "google_container_cluster" "zonal" {
  name     = "zonal-cluster"
  location = "us-central1-a"  # A ZONE creates a zonal cluster
}
```

---

## GKE Autopilot vs Standard

### Standard Mode

You manage node pools, machine types, scaling, and node-level security.

### Autopilot Mode

Google manages everything at the node level. You only deploy pods.

```hcl
# Autopilot cluster
resource "google_container_cluster" "autopilot" {
  name     = "autopilot-cluster"
  location = var.region

  enable_autopilot = true

  # Autopilot automatically enables:
  # - Workload Identity
  # - Shielded Nodes
  # - Secure Boot
  # - COS_CONTAINERD image
  # - VPC-native networking
  # - Dataplane V2

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }
}
```

| Feature | Standard | Autopilot |
|---------|----------|-----------|
| Node management | You manage | Google manages |
| Pricing | Pay per node (all resources) | Pay per pod (requested resources) |
| SSH to nodes | Yes | No |
| DaemonSets | Yes | Limited (privileged DaemonSets restricted) |
| Privileged containers | Yes | No |
| GPU workloads | Full control | Supported (limited configs) |
| HostNetwork | Yes | No |
| Machine types | You choose | Google chooses |

---

## Complete Production Cluster Configuration

```hcl
resource "google_container_cluster" "production" {
  provider = google-beta

  name     = "${var.project_id}-${var.environment}-gke"
  location = var.region

  # Use release channel for automatic version management
  release_channel {
    channel = "REGULAR"
  }

  # Remove default node pool (we create our own)
  remove_default_node_pool = true
  initial_node_count       = 1

  # VPC-native networking
  network    = var.network_id
  subnetwork = var.subnet_id

  networking_mode = "VPC_NATIVE"
  ip_allocation_policy {
    cluster_secondary_range_name  = var.pod_range_name
    services_secondary_range_name = var.service_range_name
  }

  # Dataplane V2 (eBPF)
  datapath_provider = "ADVANCED_DATAPATH"

  # Private cluster
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
    master_ipv4_cidr_block  = var.master_ipv4_cidr
  }

  # Master authorized networks
  master_authorized_networks_config {
    dynamic "cidr_blocks" {
      for_each = var.master_authorized_cidr_blocks
      content {
        cidr_block   = cidr_blocks.value.cidr
        display_name = cidr_blocks.value.name
      }
    }
  }

  # Workload Identity
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Binary Authorization
  binary_authorization {
    evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
  }

  # Gateway API
  gateway_api_config {
    channel = "CHANNEL_STANDARD"
  }

  # DNS
  dns_config {
    cluster_dns        = "CLOUD_DNS"
    cluster_dns_scope  = "CLUSTER_SCOPE"
    cluster_dns_domain = "cluster.local"
  }

  # Logging and monitoring
  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]

    managed_prometheus {
      enabled = true
    }

    advanced_datapath_observability_config {
      enable_metrics = true
      enable_relay   = false
    }
  }

  # Maintenance window
  maintenance_policy {
    recurring_window {
      start_time = "2024-01-01T04:00:00Z"
      end_time   = "2024-01-01T08:00:00Z"
      recurrence = "FREQ=WEEKLY;BYDAY=SA,SU"
    }
  }

  # Security
  master_auth {
    client_certificate_config {
      issue_client_certificate = false
    }
  }

  # Addons
  addons_config {
    http_load_balancing {
      disabled = false  # Required for Gateway API
    }
    horizontal_pod_autoscaling {
      disabled = false
    }
    gce_persistent_disk_csi_driver_config {
      enabled = true
    }
    gcs_fuse_csi_driver_config {
      enabled = true
    }
  }

  # Resource labels
  resource_labels = var.labels

  # Node pool auto-provisioning
  cluster_autoscaling {
    enabled = var.enable_nap

    dynamic "resource_limits" {
      for_each = var.enable_nap ? [1] : []
      content {
        resource_type = "cpu"
        minimum       = 4
        maximum       = var.nap_max_cpu
      }
    }

    dynamic "resource_limits" {
      for_each = var.enable_nap ? [1] : []
      content {
        resource_type = "memory"
        minimum       = 16
        maximum       = var.nap_max_memory
      }
    }
  }

  # Protect against accidental deletion
  deletion_protection = var.environment == "prod" ? true : false
}

# General-purpose node pool
resource "google_container_node_pool" "general" {
  name     = "general"
  cluster  = google_container_cluster.production.id
  location = var.region

  initial_node_count = var.general_node_count

  autoscaling {
    min_node_count = var.general_min_nodes
    max_node_count = var.general_max_nodes
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  upgrade_settings {
    max_surge       = 1
    max_unavailable = 0
    strategy        = "SURGE"
  }

  node_config {
    machine_type = var.general_machine_type
    disk_size_gb = 100
    disk_type    = "pd-ssd"
    image_type   = "COS_CONTAINERD"

    service_account = var.node_service_account_email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    metadata = {
      disable-legacy-endpoints = "true"
    }

    labels = merge(var.labels, {
      node_pool = "general"
    })
  }

  lifecycle {
    ignore_changes = [
      initial_node_count,  # Managed by autoscaler
    ]
  }
}
```

---

## Summary

Production GKE clusters require careful configuration across networking, security, and
operations dimensions. The key decisions are:

| Decision | Dev | Production |
|----------|-----|------------|
| Cluster type | Zonal Standard | Regional Standard |
| Private nodes | Optional | Required |
| Dataplane V2 | Recommended | Required |
| Workload Identity | Recommended | Required |
| Release channel | RAPID | REGULAR |
| Binary Authorization | Optional | Recommended |
| Shielded Nodes | Recommended | Required |
| Node Auto-Provisioning | Optional | Consider for variable workloads |

Next: [05-helm-kubernetes.md](./05-helm-kubernetes.md) - Terraform + Helm + K8s Integration.
