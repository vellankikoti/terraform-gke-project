output "namespace" {
  description = "Namespace where Reloader is deployed"
  value       = helm_release.reloader.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.reloader.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.reloader.status
}
