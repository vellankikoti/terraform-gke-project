output "namespace" {
  description = "Namespace where cert-manager is deployed"
  value       = helm_release.cert_manager.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.cert_manager.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.cert_manager.status
}

output "staging_issuer_name" {
  description = "Name of the Let's Encrypt staging ClusterIssuer"
  value       = var.create_cluster_issuers ? "letsencrypt-staging" : null
}

output "production_issuer_name" {
  description = "Name of the Let's Encrypt production ClusterIssuer"
  value       = var.create_cluster_issuers ? "letsencrypt-production" : null
}
