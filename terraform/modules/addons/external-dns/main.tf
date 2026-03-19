###############################################################################
# ExternalDNS - Helm Release with Cloud DNS Integration
# Automatically manages DNS records in Google Cloud DNS using Workload Identity
###############################################################################

# Kubernetes Service Account for Workload Identity
resource "kubernetes_service_account_v1" "external_dns" {
  metadata {
    name      = "external-dns"
    namespace = var.namespace
    annotations = {
      "iam.gke.io/gcp-service-account" = var.gcp_service_account_email
    }
    labels = {
      "app.kubernetes.io/name"       = "external-dns"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  depends_on = [helm_release.external_dns]
}

resource "helm_release" "external_dns" {
  name             = "external-dns"
  repository       = "https://kubernetes-sigs.github.io/external-dns"
  chart            = "external-dns"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # Cloud DNS provider
  set {
    name  = "provider.name"
    value = "google"
  }

  set {
    name  = "extraArgs[0]"
    value = "--google-project=${var.project_id}"
  }

  set {
    name  = "extraArgs[1]"
    value = "--google-zone-visibility=${var.dns_zone_visibility}"
  }

  # Domain filters
  dynamic "set" {
    for_each = var.domain_filters
    content {
      name  = "domainFilters[${set.key}]"
      value = set.value
    }
  }

  # Zone ID filters
  dynamic "set" {
    for_each = var.zone_id_filters
    content {
      name  = "zoneIdFilters[${set.key}]"
      value = set.value
    }
  }

  # DNS record ownership
  set {
    name  = "txtOwnerId"
    value = var.cluster_name
  }

  set {
    name  = "txtPrefix"
    value = var.txt_prefix
  }

  # Record management policy
  set {
    name  = "policy"
    value = var.policy
  }

  # Source resources to watch
  dynamic "set" {
    for_each = var.sources
    content {
      name  = "sources[${set.key}]"
      value = set.value
    }
  }

  # Service Account configuration for Workload Identity
  set {
    name  = "serviceAccount.create"
    value = "false"
  }

  set {
    name  = "serviceAccount.name"
    value = "external-dns"
  }

  # Sync interval
  set {
    name  = "interval"
    value = var.sync_interval
  }

  # Log level
  set {
    name  = "logLevel"
    value = var.log_level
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
    value = "128Mi"
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}

# IAM binding for Workload Identity
resource "google_service_account_iam_member" "workload_identity" {
  count = var.create_workload_identity_binding ? 1 : 0

  service_account_id = "projects/${var.project_id}/serviceAccounts/${var.gcp_service_account_email}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${var.namespace}/external-dns]"
}
