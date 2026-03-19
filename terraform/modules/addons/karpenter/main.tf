###############################################################################
# Karpenter / Node Auto-Provisioning (NAP) Alternative
# Karpenter on GKE is in preview. This module provides both:
#   1. NAP configuration as the stable production approach
#   2. Karpenter Helm release for preview/testing environments
###############################################################################

# --------------------------------------------------------------------------
# Option 1: GKE Node Auto-Provisioning (NAP) - Production Ready
# --------------------------------------------------------------------------
resource "google_container_cluster" "nap_config" {
  count = var.use_nap ? 1 : 0

  name     = var.cluster_name
  location = var.location
  project  = var.project_id

  cluster_autoscaling {
    enabled = true

    dynamic "resource_limits" {
      for_each = var.nap_resource_limits
      content {
        resource_type = resource_limits.value.resource_type
        minimum       = resource_limits.value.minimum
        maximum       = resource_limits.value.maximum
      }
    }

    auto_provisioning_defaults {
      service_account = var.nap_service_account
      oauth_scopes = [
        "https://www.googleapis.com/auth/cloud-platform",
      ]

      management {
        auto_upgrade = true
        auto_repair  = true
      }

      upgrade_settings {
        strategy        = "SURGE"
        max_surge       = 1
        max_unavailable = 0
      }

      disk_size = var.nap_disk_size_gb
      disk_type = var.nap_disk_type
      image_type = "COS_CONTAINERD"

      shielded_instance_config {
        enable_secure_boot          = true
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

# --------------------------------------------------------------------------
# Option 2: Karpenter (Preview on GKE)
# --------------------------------------------------------------------------
resource "helm_release" "karpenter" {
  count = var.use_karpenter ? 1 : 0

  name             = "karpenter"
  repository       = "oci://us-docker.pkg.dev/karpenter-gke/karpenter"
  chart            = "karpenter"
  version          = var.karpenter_chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  set {
    name  = "settings.clusterName"
    value = var.cluster_name
  }

  set {
    name  = "settings.projectID"
    value = var.project_id
  }

  set {
    name  = "settings.clusterLocation"
    value = var.location
  }

  set {
    name  = "replicas"
    value = var.karpenter_replicas
  }

  set {
    name  = "serviceAccount.annotations.iam\\.gke\\.io/gcp-service-account"
    value = var.karpenter_gcp_sa_email
  }

  set {
    name  = "resources.requests.cpu"
    value = "200m"
  }

  set {
    name  = "resources.requests.memory"
    value = "256Mi"
  }

  set {
    name  = "resources.limits.memory"
    value = "512Mi"
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}

# Karpenter GKE NodeClass (Preview)
resource "kubernetes_manifest" "gke_node_class" {
  count = var.use_karpenter ? 1 : 0

  manifest = {
    apiVersion = "karpenter.gke.io/v1alpha1"
    kind       = "GKENodeClass"
    metadata = {
      name = var.node_class_name
    }
    spec = {
      machineType       = var.karpenter_machine_families
      diskSizeGb        = var.nap_disk_size_gb
      diskType          = var.nap_disk_type
      imageType         = "COS_CONTAINERD"
      shieldedInstanceConfig = {
        enableSecureBoot          = true
        enableIntegrityMonitoring = true
      }
    }
  }

  depends_on = [helm_release.karpenter]
}

# Karpenter NodePool (Preview)
resource "kubernetes_manifest" "karpenter_node_pool" {
  count = var.use_karpenter ? 1 : 0

  manifest = {
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata = {
      name = "default"
    }
    spec = {
      template = {
        spec = {
          nodeClassRef = {
            group = "karpenter.gke.io"
            kind  = "GKENodeClass"
            name  = var.node_class_name
          }
          requirements = [
            {
              key      = "kubernetes.io/arch"
              operator = "In"
              values   = ["amd64"]
            },
            {
              key      = "karpenter.sh/capacity-type"
              operator = "In"
              values   = var.karpenter_capacity_types
            }
          ]
        }
      }
      limits = {
        cpu    = var.karpenter_cpu_limit
        memory = var.karpenter_memory_limit
      }
      disruption = {
        consolidationPolicy = var.karpenter_consolidation_policy
        consolidateAfter    = var.karpenter_consolidate_after
      }
    }
  }

  depends_on = [helm_release.karpenter]
}
