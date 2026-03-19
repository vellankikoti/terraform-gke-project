###############################################################################
# Cluster Autoscaler / Node Auto-Provisioning (NAP)
# GKE has a built-in cluster autoscaler. This module configures
# Node Auto-Provisioning (NAP) for automatic node pool creation.
###############################################################################

# Enable Node Auto-Provisioning on the GKE cluster
resource "google_container_cluster" "nap_config" {
  name     = var.cluster_name
  location = var.location
  project  = var.project_id

  # We only manage the cluster_autoscaling block; lifecycle ignores everything else
  cluster_autoscaling {
    enabled = var.enable_nap

    dynamic "resource_limits" {
      for_each = var.resource_limits
      content {
        resource_type = resource_limits.value.resource_type
        minimum       = resource_limits.value.minimum
        maximum       = resource_limits.value.maximum
      }
    }

    auto_provisioning_defaults {
      service_account = var.nap_service_account
      oauth_scopes    = var.nap_oauth_scopes

      management {
        auto_upgrade = var.auto_upgrade
        auto_repair  = var.auto_repair
      }

      upgrade_settings {
        strategy        = "SURGE"
        max_surge       = var.max_surge
        max_unavailable = var.max_unavailable
      }

      disk_size = var.disk_size_gb
      disk_type = var.disk_type

      shielded_instance_config {
        enable_secure_boot          = var.enable_secure_boot
        enable_integrity_monitoring = true
      }
    }

    autoscaling_profile = var.autoscaling_profile
  }

  lifecycle {
    ignore_changes = [
      node_pool,
      node_config,
      initial_node_count,
      network,
      subnetwork,
    ]
  }
}

# Autoscaler priority-based configuration via kubernetes_manifest
resource "kubernetes_manifest" "autoscaler_priority_config" {
  count = var.enable_priority_expander ? 1 : 0

  manifest = {
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = "cluster-autoscaler-priority-expander"
      namespace = "kube-system"
    }
    data = {
      priorities = var.priority_expander_config
    }
  }
}
