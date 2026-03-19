###############################################################################
# Metrics Server / HPA / VPA Configuration
# Metrics Server is built into GKE. This module configures HPA and VPA
# defaults and deploys PodDisruptionBudget policies.
###############################################################################

# HPA default behavior configuration via ConfigMap
resource "kubernetes_config_map_v1" "hpa_config" {
  metadata {
    name      = "hpa-default-config"
    namespace = var.namespace
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "app.kubernetes.io/component"  = "autoscaling"
    }
  }

  data = {
    "default-hpa-behavior.yaml" = yamlencode({
      behavior = {
        scaleDown = {
          stabilizationWindowSeconds = var.hpa_scale_down_stabilization
          policies = [
            {
              type          = "Percent"
              value         = var.hpa_scale_down_percent
              periodSeconds = 60
            }
          ]
        }
        scaleUp = {
          stabilizationWindowSeconds = var.hpa_scale_up_stabilization
          policies = [
            {
              type          = "Percent"
              value         = var.hpa_scale_up_percent
              periodSeconds = 60
            },
            {
              type          = "Pods"
              value         = var.hpa_scale_up_pods
              periodSeconds = 60
            }
          ]
          selectPolicy = "Max"
        }
      }
    })
  }
}

# VPA Updater configuration
resource "kubernetes_manifest" "vpa_updater_config" {
  count = var.enable_vpa_config ? 1 : 0

  manifest = {
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = "vpa-updater-config"
      namespace = "kube-system"
    }
    data = {
      "min-replicas"                   = tostring(var.vpa_min_replicas)
      "eviction-tolerance"             = tostring(var.vpa_eviction_tolerance)
      "eviction-rate-limit"            = tostring(var.vpa_eviction_rate_limit)
      "recommendation-margin-fraction" = tostring(var.vpa_recommendation_margin)
    }
  }
}

# Example VPA for kube-dns (commonly tuned on GKE)
resource "kubernetes_manifest" "vpa_kube_dns" {
  count = var.enable_kube_dns_vpa ? 1 : 0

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
        updateMode = var.vpa_update_mode
      }
      resourcePolicy = {
        containerPolicies = [
          {
            containerName = "*"
            minAllowed = {
              cpu    = "10m"
              memory = "64Mi"
            }
            maxAllowed = {
              cpu    = "1"
              memory = "1Gi"
            }
            controlledResources = ["cpu", "memory"]
          }
        ]
      }
    }
  }
}
