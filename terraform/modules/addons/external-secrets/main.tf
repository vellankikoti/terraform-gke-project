###############################################################################
# External Secrets Operator - Helm Release
# Syncs secrets from Google Secret Manager into Kubernetes Secrets
###############################################################################

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # Install CRDs
  set {
    name  = "installCRDs"
    value = "true"
  }

  # Controller replicas
  set {
    name  = "replicaCount"
    value = var.replica_count
  }

  # Workload Identity
  set {
    name  = "serviceAccount.annotations.iam\\.gke\\.io/gcp-service-account"
    value = var.gcp_service_account_email
  }

  # Webhook
  set {
    name  = "webhook.replicaCount"
    value = var.webhook_replicas
  }

  # Cert controller
  set {
    name  = "certController.replicaCount"
    value = var.cert_controller_replicas
  }

  # Resources
  set {
    name  = "resources.requests.cpu"
    value = "50m"
  }

  set {
    name  = "resources.requests.memory"
    value = "64Mi"
  }

  set {
    name  = "resources.limits.memory"
    value = "256Mi"
  }

  # Prometheus metrics
  set {
    name  = "serviceMonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  # Leader election
  set {
    name  = "leaderElect"
    value = tostring(var.replica_count > 1)
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}

# ClusterSecretStore for Google Secret Manager
resource "kubernetes_manifest" "cluster_secret_store" {
  count = var.create_cluster_secret_store ? 1 : 0

  manifest = {
    apiVersion = "external-secrets.io/v1beta1"
    kind       = "ClusterSecretStore"
    metadata = {
      name = var.secret_store_name
    }
    spec = {
      provider = {
        gcpsm = {
          projectID = var.project_id
        }
      }
    }
  }

  depends_on = [helm_release.external_secrets]
}

# Namespaced SecretStore (optional, for namespace isolation)
resource "kubernetes_manifest" "namespace_secret_stores" {
  for_each = { for store in var.namespace_secret_stores : "${store.namespace}-${store.name}" => store }

  manifest = {
    apiVersion = "external-secrets.io/v1beta1"
    kind       = "SecretStore"
    metadata = {
      name      = each.value.name
      namespace = each.value.namespace
    }
    spec = {
      provider = {
        gcpsm = {
          projectID = each.value.project_id != "" ? each.value.project_id : var.project_id
          auth = each.value.use_workload_identity ? {
            workloadIdentity = {
              clusterLocation  = each.value.cluster_location
              clusterName      = var.cluster_name
              serviceAccountRef = {
                name = each.value.k8s_service_account
              }
            }
          } : null
        }
      }
    }
  }

  depends_on = [helm_release.external_secrets]
}

# Workload Identity binding
resource "google_service_account_iam_member" "workload_identity" {
  count = var.create_workload_identity_binding ? 1 : 0

  service_account_id = "projects/${var.project_id}/serviceAccounts/${var.gcp_service_account_email}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${var.namespace}/external-secrets]"
}
