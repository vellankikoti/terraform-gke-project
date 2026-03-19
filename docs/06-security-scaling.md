# Security, Scaling, and Cost Optimization on GKE

## Table of Contents
1. [GCP Firewall Rules](#gcp-firewall-rules)
2. [Cloud KMS for Secret Encryption](#cloud-kms-for-secret-encryption)
3. [Workload Identity Deep Dive](#workload-identity-deep-dive)
4. [Binary Authorization](#binary-authorization)
5. [Security Command Center](#security-command-center)
6. [GKE Autoscaling (HPA, VPA, CA, NAP)](#gke-autoscaling)
7. [Cost Optimization Strategies](#cost-optimization-strategies)
8. [GKE Cost Dashboard](#gke-cost-dashboard)
9. [Security Hardening Checklist](#security-hardening-checklist)

---

## GCP Firewall Rules

### VPC Firewall Fundamentals

GCP firewall rules control traffic to and from VM instances (including GKE nodes).
They are stateful: if you allow inbound traffic, the return traffic is automatically allowed.

```hcl
# Allow internal communication within the VPC
resource "google_compute_firewall" "internal" {
  name    = "${var.network_name}-allow-internal"
  network = google_compute_network.main.id

  allow {
    protocol = "tcp"
    ports    = ["0-65535"]
  }
  allow {
    protocol = "udp"
    ports    = ["0-65535"]
  }
  allow {
    protocol = "icmp"
  }

  source_ranges = [
    var.subnet_cidr,      # Node CIDR
    var.pod_cidr,         # Pod CIDR
    var.service_cidr,     # Service CIDR
  ]

  priority = 1000
}

# Allow health checks from Google Cloud Load Balancers
resource "google_compute_firewall" "health_checks" {
  name    = "${var.network_name}-allow-health-checks"
  network = google_compute_network.main.id

  allow {
    protocol = "tcp"
  }

  # Google Cloud health check IP ranges
  source_ranges = [
    "35.191.0.0/16",
    "130.211.0.0/22",
    "209.85.152.0/22",
    "209.85.204.0/22",
  ]

  target_tags = ["gke-node"]
  priority    = 1000
}

# Allow GKE master to reach nodes (webhooks, metrics)
resource "google_compute_firewall" "master_to_nodes" {
  name    = "${var.network_name}-allow-master"
  network = google_compute_network.main.id

  allow {
    protocol = "tcp"
    ports    = ["443", "10250", "8443"]
  }

  source_ranges = [var.master_ipv4_cidr]
  target_tags   = ["gke-node"]
  priority      = 1000
}

# Deny all other ingress (implicit, but explicit is better for documentation)
resource "google_compute_firewall" "deny_all_ingress" {
  name    = "${var.network_name}-deny-all-ingress"
  network = google_compute_network.main.id

  deny {
    protocol = "all"
  }

  source_ranges = ["0.0.0.0/0"]
  priority      = 65534
}
```

### Firewall Rules with Tags vs Service Accounts

```hcl
# Using network tags (traditional approach)
resource "google_compute_firewall" "tagged" {
  name    = "allow-http-tagged"
  network = google_compute_network.main.id

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["web-server"]  # Only VMs with this tag
}

# Using service accounts (more secure, recommended)
resource "google_compute_firewall" "sa_based" {
  name    = "allow-http-sa"
  network = google_compute_network.main.id

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  source_ranges           = ["0.0.0.0/0"]
  target_service_accounts = [google_service_account.web.email]
}
```

### Hierarchical Firewall Policies

For organization-wide rules:

```hcl
resource "google_compute_firewall_policy" "org_policy" {
  parent      = "organizations/${var.org_id}"
  short_name  = "org-security-policy"
  description = "Organization-wide firewall policy"
}

resource "google_compute_firewall_policy_rule" "deny_ssh_internet" {
  firewall_policy = google_compute_firewall_policy.org_policy.id
  priority        = 1000
  action          = "deny"
  direction       = "INGRESS"
  description     = "Deny SSH from internet"

  match {
    src_ip_ranges = ["0.0.0.0/0"]
    layer4_configs {
      ip_protocol = "tcp"
      ports       = ["22"]
    }
  }
}
```

---

## Cloud KMS for Secret Encryption

### Application-Layer Secrets Encryption

By default, GKE encrypts etcd at rest. Application-layer secrets encryption adds
a second encryption layer using a Cloud KMS key you control:

```hcl
# Create a KMS keyring
resource "google_kms_key_ring" "gke" {
  name     = "${var.cluster_name}-keyring"
  location = var.region
}

# Create a KMS key for GKE secrets
resource "google_kms_crypto_key" "gke_secrets" {
  name     = "${var.cluster_name}-secrets-key"
  key_ring = google_kms_key_ring.gke.id

  rotation_period = "7776000s"  # 90 days

  lifecycle {
    prevent_destroy = true
  }
}

# Grant GKE access to the KMS key
resource "google_kms_crypto_key_iam_member" "gke_encrypt" {
  crypto_key_id = google_kms_crypto_key.gke_secrets.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:service-${data.google_project.current.number}@container-engine-robot.iam.gserviceaccount.com"
}

# Enable on the cluster
resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  location = var.region

  database_encryption {
    state    = "ENCRYPTED"
    key_name = google_kms_crypto_key.gke_secrets.id
  }

  depends_on = [google_kms_crypto_key_iam_member.gke_encrypt]
}
```

### Using KMS with Terraform State

Encrypt the Terraform state bucket itself:

```hcl
resource "google_kms_crypto_key" "state_encryption" {
  name     = "terraform-state-key"
  key_ring = google_kms_key_ring.gke.id
}

resource "google_storage_bucket" "terraform_state" {
  name     = "${var.project_id}-terraform-state"
  location = var.region

  encryption {
    default_kms_key_name = google_kms_crypto_key.state_encryption.id
  }

  versioning {
    enabled = true
  }

  uniform_bucket_level_access = true
}
```

---

## Workload Identity Deep Dive

### Architecture

```
Pod (Kubernetes ServiceAccount: "my-app")
  |
  | 1. Requests token from GKE metadata server
  v
GKE Metadata Server (runs on each node)
  |
  | 2. Exchanges Kubernetes token for federated token
  v
Google Security Token Service (STS)
  |
  | 3. Returns GCP access token scoped to the GCP SA
  v
Pod uses GCP access token to call APIs
  (e.g., Cloud Storage, Cloud SQL, Pub/Sub)
```

### Common IAM Roles for Workload Identity

```hcl
# Application that reads from Cloud Storage
resource "google_project_iam_member" "app_storage_reader" {
  project = var.project_id
  role    = "roles/storage.objectViewer"
  member  = "serviceAccount:${google_service_account.app.email}"
}

# Application that writes to Cloud SQL
resource "google_project_iam_member" "app_cloudsql" {
  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = "serviceAccount:${google_service_account.app.email}"
}

# Application that publishes to Pub/Sub
resource "google_project_iam_member" "app_pubsub" {
  project = var.project_id
  role    = "roles/pubsub.publisher"
  member  = "serviceAccount:${google_service_account.app.email}"
}

# cert-manager needs DNS admin for DNS01 challenges
resource "google_project_iam_member" "cert_manager_dns" {
  project = var.project_id
  role    = "roles/dns.admin"
  member  = "serviceAccount:${google_service_account.cert_manager.email}"
}

# external-dns needs DNS admin
resource "google_project_iam_member" "external_dns" {
  project = var.project_id
  role    = "roles/dns.admin"
  member  = "serviceAccount:${google_service_account.external_dns.email}"
}
```

### Multi-Namespace Workload Identity

```hcl
# One GCP SA can be used by multiple K8s SAs
resource "google_service_account_iam_member" "workload_identity_bindings" {
  for_each = {
    "production/api-server"   = google_service_account.api_sa.name
    "production/worker"       = google_service_account.worker_sa.name
    "staging/api-server"      = google_service_account.api_sa_staging.name
  }

  service_account_id = each.value
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${each.key}]"
}
```

### Verifying Workload Identity

After deploying, verify from inside a pod:

```bash
# Inside the pod:
curl -H "Metadata-Flavor: Google" \
  http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/email

# Should return: my-app-sa@my-project.iam.gserviceaccount.com

# Test access:
gcloud auth list
# Should show the GCP service account
```

---

## Binary Authorization

### How It Works

Binary Authorization validates container images before they can run on GKE. It uses
cryptographic attestations to verify that images have passed required checks (CI/CD build,
vulnerability scanning, code review).

```hcl
# Create an attestor
resource "google_binary_authorization_attestor" "build_attestor" {
  name = "build-attestor"

  attestation_authority_note {
    note_reference = google_container_analysis_note.build.name

    public_keys {
      id = "projects/${var.project_id}/locations/global/keyRings/attestor-keys/cryptoKeys/build-key/cryptoKeyVersions/1"

      pkix_public_key {
        public_key_pem      = var.attestor_public_key
        signature_algorithm = "ECDSA_P256_SHA256"
      }
    }
  }
}

# Create the Container Analysis note
resource "google_container_analysis_note" "build" {
  name = "build-attestor-note"

  attestation_authority {
    hint {
      human_readable_name = "Build Attestor"
    }
  }
}

# Binary Authorization policy
resource "google_binary_authorization_policy" "policy" {
  # Exempt images from specific registries
  admission_whitelist_patterns {
    name_pattern = "gcr.io/google-containers/*"
  }
  admission_whitelist_patterns {
    name_pattern = "gcr.io/gke-release/*"
  }
  admission_whitelist_patterns {
    name_pattern = "docker.io/library/*"
  }

  # Default rule: require attestation
  default_admission_rule {
    evaluation_mode  = "REQUIRE_ATTESTATION"
    enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"

    require_attestations_by = [
      google_binary_authorization_attestor.build_attestor.name
    ]
  }

  # Per-cluster rules (optional)
  cluster_admission_rules {
    cluster                 = "${var.region}.${var.cluster_name}"
    evaluation_mode         = "REQUIRE_ATTESTATION"
    enforcement_mode        = "ENFORCED_BLOCK_AND_AUDIT_LOG"
    require_attestations_by = [
      google_binary_authorization_attestor.build_attestor.name
    ]
  }
}
```

---

## Security Command Center

### Enabling SCC Findings

```hcl
# Enable Security Command Center API
resource "google_project_service" "scc" {
  service = "securitycenter.googleapis.com"
}

# Enable Container Threat Detection
resource "google_project_service" "container_threat_detection" {
  service = "containerthreatdetection.googleapis.com"
}
```

### What SCC Detects for GKE

Security Command Center monitors GKE clusters for:

- **Container Threat Detection**: Detects suspicious binary execution, reverse shells, cryptocurrency mining.
- **Vulnerability Scanner**: Scans container images for known CVEs.
- **Misconfiguration Findings**: Detects clusters without Workload Identity, private networking, etc.
- **IAM Findings**: Over-privileged service accounts, unused permissions.

### Exporting SCC Findings

```hcl
resource "google_scc_notification_config" "gke_findings" {
  config_id    = "gke-findings"
  organization = var.org_id
  description  = "GKE security findings"

  pubsub_topic = google_pubsub_topic.scc_notifications.id

  streaming_config {
    filter = "category = \"CONTAINER_THREAT_DETECTION\" OR category = \"GKE_MISCONFIGURATION\""
  }
}

resource "google_pubsub_topic" "scc_notifications" {
  name = "scc-gke-notifications"
}
```

---

## GKE Autoscaling

### Four Layers of Autoscaling

GKE provides four autoscaling mechanisms, each operating at a different layer:

```
Layer 4: Node Auto-Provisioning (NAP)
  Creates/deletes entire node pools based on workload needs

Layer 3: Cluster Autoscaler (CA)
  Adds/removes nodes within existing node pools

Layer 2: Vertical Pod Autoscaler (VPA)
  Adjusts CPU/memory requests for individual pods

Layer 1: Horizontal Pod Autoscaler (HPA)
  Adjusts replica count based on metrics
```

### Horizontal Pod Autoscaler (HPA)

```hcl
resource "kubernetes_horizontal_pod_autoscaler_v2" "app" {
  metadata {
    name      = "app-hpa"
    namespace = "production"
  }

  spec {
    min_replicas = 3
    max_replicas = 50

    scale_target_ref {
      api_version = "apps/v1"
      kind        = "Deployment"
      name        = "app"
    }

    # Scale based on CPU
    metric {
      type = "Resource"
      resource {
        name = "cpu"
        target {
          type                = "Utilization"
          average_utilization = 70
        }
      }
    }

    # Scale based on memory
    metric {
      type = "Resource"
      resource {
        name = "memory"
        target {
          type                = "Utilization"
          average_utilization = 80
        }
      }
    }

    # Scale based on custom metric (requests per second)
    metric {
      type = "Pods"
      pods {
        metric {
          name = "http_requests_per_second"
        }
        target {
          type          = "AverageValue"
          average_value = "100"
        }
      }
    }

    behavior {
      scale_up {
        stabilization_window_seconds = 60
        select_policy                = "Max"
        policy {
          type           = "Percent"
          value          = 100
          period_seconds = 60
        }
      }
      scale_down {
        stabilization_window_seconds = 300
        select_policy                = "Min"
        policy {
          type           = "Percent"
          value          = 10
          period_seconds = 60
        }
      }
    }
  }
}
```

### Vertical Pod Autoscaler (VPA)

```hcl
resource "kubernetes_manifest" "vpa" {
  manifest = {
    apiVersion = "autoscaling.k8s.io/v1"
    kind       = "VerticalPodAutoscaler"
    metadata = {
      name      = "app-vpa"
      namespace = "production"
    }
    spec = {
      targetRef = {
        apiVersion = "apps/v1"
        kind       = "Deployment"
        name       = "app"
      }
      updatePolicy = {
        updateMode = "Auto"  # or "Off" for recommendation-only mode
      }
      resourcePolicy = {
        containerPolicies = [{
          containerName = "app"
          minAllowed = {
            cpu    = "100m"
            memory = "128Mi"
          }
          maxAllowed = {
            cpu    = "4"
            memory = "8Gi"
          }
        }]
      }
    }
  }
}
```

### Cluster Autoscaler (CA)

```hcl
resource "google_container_node_pool" "general" {
  name    = "general"
  cluster = google_container_cluster.primary.id

  # Cluster Autoscaler configuration
  autoscaling {
    min_node_count  = 3    # Minimum nodes per zone
    max_node_count  = 20   # Maximum nodes per zone
    location_policy = "BALANCED"  # Distribute evenly across zones
  }

  # Important: ignore node_count changes since CA manages it
  lifecycle {
    ignore_changes = [initial_node_count, node_count]
  }
}
```

### Node Auto-Provisioning (NAP)

See the detailed configuration in [04-gke-production.md](./04-gke-production.md#node-auto-provisioning-nap).

---

## Cost Optimization Strategies

### Spot VMs (Preemptible Nodes)

Spot VMs cost 60-91% less than regular VMs but can be reclaimed at any time:

```hcl
resource "google_container_node_pool" "spot" {
  name    = "spot-compute"
  cluster = google_container_cluster.primary.id

  autoscaling {
    min_node_count = 0
    max_node_count = 50
  }

  node_config {
    spot         = true
    machine_type = "n2-standard-8"

    # Taint spot nodes so only tolerating workloads are scheduled
    taint {
      key    = "cloud.google.com/gke-spot"
      value  = "true"
      effect = "NO_SCHEDULE"
    }

    labels = {
      "cloud.google.com/gke-spot" = "true"
    }
  }
}
```

### Using Spot Nodes in Deployments

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: batch-processor
spec:
  replicas: 10
  template:
    spec:
      tolerations:
        - key: cloud.google.com/gke-spot
          operator: Equal
          value: "true"
          effect: NoSchedule
      nodeSelector:
        cloud.google.com/gke-spot: "true"
      terminationGracePeriodSeconds: 25
      containers:
        - name: processor
          resources:
            requests:
              cpu: "2"
              memory: "4Gi"
```

### Machine Family Selection

| Family | Use Case | Cost | Performance |
|--------|----------|------|-------------|
| E2 | General purpose, cost-optimized | Lowest | Good |
| N2 | General purpose, balanced | Medium | Better |
| N2D | AMD-based, cost-effective | Medium-Low | Better |
| C2 | Compute-intensive | Higher | Best CPU |
| C2D | AMD compute-intensive | Medium-High | Best AMD CPU |
| M2 | Memory-intensive | Highest | Most memory |
| T2D | Scale-out workloads | Low | Good throughput |

```hcl
# Cost-optimized dev environment
resource "google_container_node_pool" "dev" {
  node_config {
    machine_type = "e2-medium"      # 2 vCPU, 4 GB - cheapest option
    spot         = true              # 60-91% discount
    disk_size_gb = 30                # Minimum disk
    disk_type    = "pd-standard"     # HDD instead of SSD
  }
}

# Production workload
resource "google_container_node_pool" "prod" {
  node_config {
    machine_type = "n2-standard-4"  # 4 vCPU, 16 GB - good balance
    spot         = false             # Reliable
    disk_size_gb = 100
    disk_type    = "pd-ssd"          # SSD for production
  }
}
```

### Committed Use Discounts (CUDs)

CUDs provide 1-year (20% discount) or 3-year (57% discount) commitments:

```hcl
# CUDs are purchased at the billing account level, not through Terraform.
# However, you can track CUD coverage with labels:
resource "google_container_node_pool" "cud_covered" {
  node_config {
    machine_type = "n2-standard-4"

    labels = {
      cost_type     = "committed"
      commitment_id = "cud-2024-n2-standard"
    }
  }
}
```

### Right-Sizing with VPA Recommendations

```bash
# Get VPA recommendations (after VPA has collected data for 24+ hours):
kubectl get vpa app-vpa -n production -o jsonpath='{.status.recommendation}'

# Example output:
# {
#   "containerRecommendations": [{
#     "containerName": "app",
#     "lowerBound": {"cpu": "100m", "memory": "128Mi"},
#     "target": {"cpu": "250m", "memory": "256Mi"},      <-- Use this
#     "upperBound": {"cpu": "500m", "memory": "512Mi"}
#   }]
# }
```

### Resource Quotas for Cost Control

```hcl
resource "kubernetes_resource_quota" "team_budget" {
  metadata {
    name      = "team-budget"
    namespace = "team-a"
  }

  spec {
    hard = {
      "requests.cpu"    = "20"       # 20 CPU cores max
      "requests.memory" = "40Gi"     # 40 GB memory max
      "limits.cpu"      = "40"
      "limits.memory"   = "80Gi"
      "pods"            = "100"
      "services"        = "20"
    }
  }
}
```

---

## GKE Cost Dashboard

### Enabling GKE Cost Allocation

```hcl
resource "google_container_cluster" "primary" {
  name     = "primary"
  location = var.region

  cost_management_config {
    enabled = true
  }

  resource_labels = {
    environment = var.environment
    team        = var.team
    cost_center = var.cost_center
  }
}
```

### BigQuery Export for Cost Analysis

```hcl
# Export billing data to BigQuery
resource "google_bigquery_dataset" "billing" {
  dataset_id = "gke_billing"
  location   = "US"
}

# Query example (run in BigQuery):
# SELECT
#   labels.value AS namespace,
#   SUM(cost) AS total_cost
# FROM `project.dataset.gcp_billing_export_v1_XXXXX`
# WHERE service.description = 'Kubernetes Engine'
# GROUP BY namespace
# ORDER BY total_cost DESC
```

---

## Security Hardening Checklist

### Cluster Level

```hcl
resource "google_container_cluster" "hardened" {
  # 1. Private cluster
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = true  # Most restrictive
    master_ipv4_cidr_block  = "172.16.0.0/28"
  }

  # 2. Workload Identity
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # 3. Dataplane V2 (includes network policy)
  datapath_provider = "ADVANCED_DATAPATH"

  # 4. Binary Authorization
  binary_authorization {
    evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
  }

  # 5. Application-layer secrets encryption
  database_encryption {
    state    = "ENCRYPTED"
    key_name = google_kms_crypto_key.gke_secrets.id
  }

  # 6. Disable legacy metadata endpoints
  node_config {
    metadata = {
      disable-legacy-endpoints = "true"
    }
  }

  # 7. Master authorized networks
  master_authorized_networks_config {
    cidr_blocks {
      cidr_block   = "10.0.0.0/8"
      display_name = "Internal only"
    }
  }

  # 8. Release channel for automatic security patches
  release_channel {
    channel = "REGULAR"
  }

  # 9. Cloud Logging and Monitoring
  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
    managed_prometheus { enabled = true }
  }

  # 10. No client certificate auth
  master_auth {
    client_certificate_config {
      issue_client_certificate = false
    }
  }
}
```

### Node Level

```hcl
resource "google_container_node_pool" "hardened" {
  node_config {
    # 11. Shielded nodes
    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    # 12. Container-Optimized OS
    image_type = "COS_CONTAINERD"

    # 13. Workload Identity on nodes
    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    # 14. Least-privilege service account
    service_account = google_service_account.gke_nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    # 15. Disable legacy metadata
    metadata = {
      disable-legacy-endpoints = "true"
    }
  }
}
```

### Kubernetes Level

```yaml
# 16. Pod Security Standards
apiVersion: v1
kind: Namespace
metadata:
  name: production
  labels:
    pod-security.kubernetes.io/enforce: restricted
    pod-security.kubernetes.io/audit: restricted
    pod-security.kubernetes.io/warn: restricted

---
# 17. Default deny NetworkPolicy
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
  namespace: production
spec:
  podSelector: {}
  policyTypes:
    - Ingress
    - Egress
```

---

## Summary

| Category | Strategy | Impact |
|----------|----------|--------|
| Security | Workload Identity | Eliminates service account key management |
| Security | Private cluster | No public IPs on nodes |
| Security | Binary Authorization | Only trusted images can run |
| Security | KMS encryption | Customer-managed encryption keys |
| Scaling | HPA | Scale pods based on metrics |
| Scaling | VPA | Right-size pod resource requests |
| Scaling | CA | Scale nodes to fit pod demand |
| Scaling | NAP | Automatically create optimal node pools |
| Cost | Spot VMs | 60-91% savings for fault-tolerant workloads |
| Cost | Right-sizing | VPA recommendations prevent over-provisioning |
| Cost | CUDs | 20-57% savings for stable workloads |
| Cost | E2 instances | Cheapest machine family for general workloads |

Next: [07-testing.md](./07-testing.md) - Testing Strategies.
