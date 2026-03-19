###############################################################################
# GKE Managed Certificates
# Creates Google-managed SSL certificates via kubernetes_manifest resources
###############################################################################

resource "kubernetes_manifest" "managed_certificate" {
  for_each = { for cert in var.certificates : cert.name => cert }

  manifest = {
    apiVersion = "networking.gke.io/v1"
    kind       = "ManagedCertificate"
    metadata = {
      name      = each.value.name
      namespace = each.value.namespace
    }
    spec = {
      domains = each.value.domains
    }
  }
}

# FrontendConfig for HTTPS redirect
resource "kubernetes_manifest" "frontend_config" {
  for_each = { for fc in var.frontend_configs : fc.name => fc }

  manifest = {
    apiVersion = "networking.gke.io/v1beta1"
    kind       = "FrontendConfig"
    metadata = {
      name      = each.value.name
      namespace = each.value.namespace
    }
    spec = {
      redirectToHttps = {
        enabled          = each.value.redirect_to_https
        responseCodeName = each.value.redirect_response_code
      }
      sslPolicy = each.value.ssl_policy
    }
  }
}

# SSL Policy for enforcing TLS version
resource "google_compute_ssl_policy" "tls_policy" {
  count = var.create_ssl_policy ? 1 : 0

  name            = "${var.cluster_name}-ssl-policy"
  project         = var.project_id
  profile         = var.ssl_policy_profile
  min_tls_version = var.min_tls_version
}
