###############################################################################
# cert-manager - Helm Release with Let's Encrypt and Cloud DNS Solver
# Automated TLS certificate management with ACME protocol
###############################################################################

resource "helm_release" "cert_manager" {
  name             = "cert-manager"
  repository       = "https://charts.jetstack.io"
  chart            = "cert-manager"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # Install CRDs
  set {
    name  = "crds.enabled"
    value = "true"
  }

  set {
    name  = "crds.keep"
    value = "true"
  }

  # Controller settings
  set {
    name  = "replicaCount"
    value = var.replica_count
  }

  # Workload Identity for Cloud DNS solver
  set {
    name  = "serviceAccount.annotations.iam\\.gke\\.io/gcp-service-account"
    value = var.gcp_service_account_email
  }

  # Enable Prometheus metrics
  set {
    name  = "prometheus.enabled"
    value = tostring(var.enable_metrics)
  }

  set {
    name  = "prometheus.servicemonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  # Global settings
  set {
    name  = "global.leaderElection.namespace"
    value = var.namespace
  }

  # Resource requests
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

  # Webhook resources
  set {
    name  = "webhook.resources.requests.cpu"
    value = "25m"
  }

  set {
    name  = "webhook.resources.requests.memory"
    value = "32Mi"
  }

  # cainjector resources
  set {
    name  = "cainjector.resources.requests.cpu"
    value = "25m"
  }

  set {
    name  = "cainjector.resources.requests.memory"
    value = "64Mi"
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}

# Let's Encrypt Staging ClusterIssuer
resource "kubernetes_manifest" "letsencrypt_staging" {
  count = var.create_cluster_issuers ? 1 : 0

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "letsencrypt-staging"
    }
    spec = {
      acme = {
        server = "https://acme-staging-v02.api.letsencrypt.org/directory"
        email  = var.acme_email
        privateKeySecretRef = {
          name = "letsencrypt-staging-key"
        }
        solvers = [
          {
            dns01 = {
              cloudDNS = {
                project = var.project_id
              }
            }
            selector = var.issuer_selector != null ? var.issuer_selector : {}
          }
        ]
      }
    }
  }

  depends_on = [helm_release.cert_manager]
}

# Let's Encrypt Production ClusterIssuer
resource "kubernetes_manifest" "letsencrypt_production" {
  count = var.create_cluster_issuers ? 1 : 0

  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "letsencrypt-production"
    }
    spec = {
      acme = {
        server = "https://acme-v02.api.letsencrypt.org/directory"
        email  = var.acme_email
        privateKeySecretRef = {
          name = "letsencrypt-production-key"
        }
        solvers = [
          {
            dns01 = {
              cloudDNS = {
                project = var.project_id
              }
            }
            selector = var.issuer_selector != null ? var.issuer_selector : {}
          }
        ]
      }
    }
  }

  depends_on = [helm_release.cert_manager]
}

# IAM binding for Workload Identity
resource "google_service_account_iam_member" "workload_identity" {
  count = var.create_workload_identity_binding ? 1 : 0

  service_account_id = "projects/${var.project_id}/serviceAccounts/${var.gcp_service_account_email}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${var.namespace}/cert-manager]"
}
