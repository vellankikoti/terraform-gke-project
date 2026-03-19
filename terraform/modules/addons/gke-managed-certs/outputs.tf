output "certificate_names" {
  description = "Names of the created managed certificates"
  value       = [for cert in kubernetes_manifest.managed_certificate : cert.manifest.metadata.name]
}

output "ssl_policy_name" {
  description = "Name of the SSL policy"
  value       = var.create_ssl_policy ? google_compute_ssl_policy.tls_policy[0].name : null
}

output "ssl_policy_self_link" {
  description = "Self-link of the SSL policy"
  value       = var.create_ssl_policy ? google_compute_ssl_policy.tls_policy[0].self_link : null
}
