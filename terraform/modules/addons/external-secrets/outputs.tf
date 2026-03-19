output "namespace" {
  description = "Namespace where External Secrets Operator is deployed"
  value       = helm_release.external_secrets.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.external_secrets.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.external_secrets.status
}

output "cluster_secret_store_name" {
  description = "Name of the ClusterSecretStore"
  value       = var.create_cluster_secret_store ? var.secret_store_name : null
}
