# =============================================================================
# Google Kubernetes Engine (GKE) Module
# =============================================================================
# Production-grade GKE cluster with Workload Identity, Dataplane V2,
# Shielded Nodes, Cloud KMS encryption, and managed node pools.
# =============================================================================

# -----------------------------------------------------------------------------
# Service Account for GKE Nodes (least privilege)
# -----------------------------------------------------------------------------

resource "google_service_account" "gke_nodes" {
  account_id   = "sa-${var.cluster_name}-nodes"
  display_name = "GKE Node Service Account for ${var.cluster_name}"
  project      = var.project_id
}

resource "google_project_iam_member" "gke_node_roles" {
  for_each = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/stackdriver.resourceMetadata.writer",
    "roles/artifactregistry.reader",
    "roles/storage.objectViewer",
  ])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.gke_nodes.email}"
}

# -----------------------------------------------------------------------------
# Cloud KMS for Secret Encryption
# -----------------------------------------------------------------------------

resource "google_kms_key_ring" "gke" {
  count    = var.enable_secret_encryption ? 1 : 0
  name     = "kr-${var.cluster_name}"
  location = var.region
  project  = var.project_id
}

resource "google_kms_crypto_key" "gke" {
  count           = var.enable_secret_encryption ? 1 : 0
  name            = "key-${var.cluster_name}-secrets"
  key_ring        = google_kms_key_ring.gke[0].id
  rotation_period = "7776000s" # 90 days

  lifecycle {
    prevent_destroy = true
  }
}

# Grant the GKE service agent access to the KMS key
data "google_project" "current" {
  project_id = var.project_id
}

resource "google_kms_crypto_key_iam_member" "gke_encrypt" {
  count         = var.enable_secret_encryption ? 1 : 0
  crypto_key_id = google_kms_crypto_key.gke[0].id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:service-${data.google_project.current.number}@container-engine-robot.iam.gserviceaccount.com"
}

# -----------------------------------------------------------------------------
# GKE Cluster
# -----------------------------------------------------------------------------

resource "google_container_cluster" "main" {
  name     = var.cluster_name
  project  = var.project_id
  location = var.region

  # Remove default node pool and manage separately
  remove_default_node_pool = true
  initial_node_count       = 1

  # Networking
  network    = var.vpc_id
  subnetwork = var.subnet_id

  networking_mode = "VPC_NATIVE"
  ip_allocation_policy {
    cluster_secondary_range_name  = var.pods_secondary_range_name
    services_secondary_range_name = var.services_secondary_range_name
  }

  # Private cluster configuration
  dynamic "private_cluster_config" {
    for_each = var.private_cluster ? [1] : []
    content {
      enable_private_nodes    = true
      enable_private_endpoint = false
      master_ipv4_cidr_block  = var.master_ipv4_cidr_block
    }
  }

  # Master authorized networks
  dynamic "master_authorized_networks_config" {
    for_each = length(var.master_authorized_networks) > 0 ? [1] : []
    content {
      dynamic "cidr_blocks" {
        for_each = var.master_authorized_networks
        content {
          cidr_block   = cidr_blocks.value.cidr_block
          display_name = cidr_blocks.value.display_name
        }
      }
    }
  }

  # Release channel
  release_channel {
    channel = var.release_channel
  }

  # Workload Identity
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Dataplane V2 (eBPF-based networking)
  datapath_provider = var.dataplane_v2 ? "ADVANCED_DATAPATH" : "LEGACY_DATAPATH"

  # Shielded Nodes
  enable_shielded_nodes = var.enable_shielded_nodes

  # Binary Authorization
  dynamic "binary_authorization" {
    for_each = var.enable_binary_authorization ? [1] : []
    content {
      evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
    }
  }

  # Secret encryption with Cloud KMS
  dynamic "database_encryption" {
    for_each = var.enable_secret_encryption ? [1] : []
    content {
      state    = "ENCRYPTED"
      key_name = google_kms_crypto_key.gke[0].id
    }
  }

  # Logging and Monitoring
  logging_service    = var.logging_service
  monitoring_service = var.monitoring_service

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
    managed_prometheus {
      enabled = var.enable_managed_prometheus
    }
  }

  # Maintenance window
  maintenance_policy {
    recurring_window {
      start_time = "2024-01-01T00:00:00Z"
      end_time   = "2024-01-01T04:00:00Z"
      recurrence = "FREQ=WEEKLY;BYDAY=SU"
    }
  }

  # Cluster autoscaling (Node Auto-Provisioning)
  dynamic "cluster_autoscaling" {
    for_each = var.enable_nap ? [1] : []
    content {
      enabled = true
      resource_limits {
        resource_type = "cpu"
        minimum       = var.nap_min_cpu
        maximum       = var.nap_max_cpu
      }
      resource_limits {
        resource_type = "memory"
        minimum       = var.nap_min_memory
        maximum       = var.nap_max_memory
      }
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
      }
    }
  }

  # Vertical Pod Autoscaling
  vertical_pod_autoscaling {
    enabled = var.enable_vpa
  }

  # Gateway API support
  gateway_api_config {
    channel = "CHANNEL_STANDARD"
  }

  # DNS config
  dns_config {
    cluster_dns        = "CLOUD_DNS"
    cluster_dns_scope  = "CLUSTER_SCOPE"
  }

  # Addons
  addons_config {
    http_load_balancing {
      disabled = false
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
    dns_cache_config {
      enabled = true
    }
  }

  resource_labels = merge(var.labels, {
    environment = var.environment
    cluster     = var.cluster_name
  })

  lifecycle {
    ignore_changes = [
      initial_node_count,
    ]
  }

  depends_on = [
    google_kms_crypto_key_iam_member.gke_encrypt,
  ]
}

# -----------------------------------------------------------------------------
# Node Pools
# -----------------------------------------------------------------------------

resource "google_container_node_pool" "system" {
  name       = var.default_node_pool.name
  project    = var.project_id
  location   = var.region
  cluster    = google_container_cluster.main.name
  node_count = var.default_node_pool.node_count

  autoscaling {
    min_node_count = var.default_node_pool.min_count
    max_node_count = var.default_node_pool.max_count
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  upgrade_settings {
    max_surge       = 1
    max_unavailable = 0
  }

  node_config {
    machine_type    = var.default_node_pool.machine_type
    disk_size_gb    = var.default_node_pool.disk_size_gb
    disk_type       = var.default_node_pool.disk_type
    image_type      = var.default_node_pool.image_type
    service_account = google_service_account.gke_nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    labels = merge(var.default_node_pool.labels, {
      "node-pool" = var.default_node_pool.name
    })

    dynamic "taint" {
      for_each = var.default_node_pool.taints
      content {
        key    = taint.value.key
        value  = taint.value.value
        effect = taint.value.effect
      }
    }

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
  }

  lifecycle {
    ignore_changes = [
      node_count,
    ]
  }
}

resource "google_container_node_pool" "additional" {
  for_each   = var.additional_node_pools
  name       = each.key
  project    = var.project_id
  location   = var.region
  cluster    = google_container_cluster.main.name
  node_count = each.value.node_count

  autoscaling {
    min_node_count = each.value.min_count
    max_node_count = each.value.max_count
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  upgrade_settings {
    max_surge       = 1
    max_unavailable = 0
  }

  node_config {
    machine_type    = each.value.machine_type
    disk_size_gb    = each.value.disk_size_gb
    disk_type       = each.value.disk_type
    image_type      = each.value.image_type
    spot            = each.value.spot
    service_account = google_service_account.gke_nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    labels = merge(each.value.labels, {
      "node-pool" = each.key
    })

    dynamic "taint" {
      for_each = each.value.taints
      content {
        key    = taint.value.key
        value  = taint.value.value
        effect = taint.value.effect
      }
    }

    workload_metadata_config {
      mode = "GKE_METADATA"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    tags = each.value.tags

    metadata = {
      disable-legacy-endpoints = "true"
    }
  }

  lifecycle {
    ignore_changes = [
      node_count,
    ]
  }
}
