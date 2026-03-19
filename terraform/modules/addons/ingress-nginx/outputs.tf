output "namespace" {
  description = "Namespace where ingress-nginx is deployed"
  value       = helm_release.ingress_nginx.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.ingress_nginx.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.ingress_nginx.status
}

output "chart_version" {
  description = "Deployed chart version"
  value       = helm_release.ingress_nginx.version
}
