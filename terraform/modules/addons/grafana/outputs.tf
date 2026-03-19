output "namespace" {
  description = "Namespace where Grafana is deployed"
  value       = helm_release.grafana.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.grafana.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.grafana.status
}

output "grafana_url" {
  description = "Internal Grafana URL"
  value       = "http://grafana.${var.namespace}.svc.cluster.local:80"
}
