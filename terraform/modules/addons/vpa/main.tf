###############################################################################
# VPA - Vertical Pod Autoscaler Configuration
# VPA is built into GKE. This module creates VPA policies for workloads.
###############################################################################

# VPA policy for system workloads
resource "kubernetes_manifest" "vpa_policies" {
  for_each = { for vpa in var.vpa_policies : vpa.name => vpa }

  manifest = {
    apiVersion = "autoscaling.k8s.io/v1"
    kind       = "VerticalPodAutoscaler"
    metadata = {
      name      = each.value.name
      namespace = each.value.namespace
    }
    spec = {
      targetRef = {
        apiVersion = each.value.target_api_version
        kind       = each.value.target_kind
        name       = each.value.target_name
      }
      updatePolicy = {
        updateMode  = each.value.update_mode
        minReplicas = each.value.min_replicas
      }
      resourcePolicy = {
        containerPolicies = [
          for cp in each.value.container_policies : {
            containerName = cp.container_name
            minAllowed = {
              cpu    = cp.min_cpu
              memory = cp.min_memory
            }
            maxAllowed = {
              cpu    = cp.max_cpu
              memory = cp.max_memory
            }
            controlledResources = cp.controlled_resources
            controlledValues    = cp.controlled_values
            mode                = cp.mode
          }
        ]
      }
    }
  }
}

# Default VPA for common GKE system components
resource "kubernetes_manifest" "vpa_kube_dns" {
  count = var.enable_system_vpas ? 1 : 0

  manifest = {
    apiVersion = "autoscaling.k8s.io/v1"
    kind       = "VerticalPodAutoscaler"
    metadata = {
      name      = "kube-dns-vpa"
      namespace = "kube-system"
    }
    spec = {
      targetRef = {
        apiVersion = "apps/v1"
        kind       = "Deployment"
        name       = "kube-dns"
      }
      updatePolicy = {
        updateMode = var.system_vpa_update_mode
      }
      resourcePolicy = {
        containerPolicies = [
          {
            containerName = "kubedns"
            minAllowed = {
              cpu    = "10m"
              memory = "64Mi"
            }
            maxAllowed = {
              cpu    = "500m"
              memory = "512Mi"
            }
            controlledResources = ["cpu", "memory"]
          },
          {
            containerName = "dnsmasq"
            minAllowed = {
              cpu    = "5m"
              memory = "32Mi"
            }
            maxAllowed = {
              cpu    = "200m"
              memory = "256Mi"
            }
            controlledResources = ["cpu", "memory"]
          },
          {
            containerName = "sidecar"
            minAllowed = {
              cpu    = "5m"
              memory = "16Mi"
            }
            maxAllowed = {
              cpu    = "100m"
              memory = "128Mi"
            }
            controlledResources = ["cpu", "memory"]
          }
        ]
      }
    }
  }
}

resource "kubernetes_manifest" "vpa_metrics_server" {
  count = var.enable_system_vpas ? 1 : 0

  manifest = {
    apiVersion = "autoscaling.k8s.io/v1"
    kind       = "VerticalPodAutoscaler"
    metadata = {
      name      = "metrics-server-vpa"
      namespace = "kube-system"
    }
    spec = {
      targetRef = {
        apiVersion = "apps/v1"
        kind       = "Deployment"
        name       = "metrics-server-v0.7.2"
      }
      updatePolicy = {
        updateMode = var.system_vpa_update_mode
      }
      resourcePolicy = {
        containerPolicies = [
          {
            containerName = "*"
            minAllowed = {
              cpu    = "25m"
              memory = "64Mi"
            }
            maxAllowed = {
              cpu    = "500m"
              memory = "512Mi"
            }
            controlledResources = ["cpu", "memory"]
          }
        ]
      }
    }
  }
}

# ConfigMap for VPA recommender tuning
resource "kubernetes_config_map_v1" "vpa_recommender_config" {
  count = var.create_recommender_config ? 1 : 0

  metadata {
    name      = "vpa-recommender-config"
    namespace = "kube-system"
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  data = {
    "recommendation-margin-fraction"   = tostring(var.recommendation_margin_fraction)
    "pod-recommendation-min-cpu-milli" = tostring(var.pod_min_cpu_milli)
    "pod-recommendation-min-mem-mb"    = tostring(var.pod_min_mem_mb)
    "target-cpu-percentile"            = tostring(var.target_cpu_percentile)
    "target-mem-percentile"            = tostring(var.target_mem_percentile)
  }
}
