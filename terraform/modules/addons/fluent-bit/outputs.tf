output "namespace" {
  description = "Namespace where Fluent Bit is deployed"
  value       = helm_release.fluent_bit.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.fluent_bit.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.fluent_bit.status
}
