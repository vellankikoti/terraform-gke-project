output "namespace" {
  description = "Namespace where external-dns is deployed"
  value       = helm_release.external_dns.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.external_dns.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.external_dns.status
}

output "service_account_name" {
  description = "Kubernetes service account name"
  value       = kubernetes_service_account_v1.external_dns.metadata[0].name
}
