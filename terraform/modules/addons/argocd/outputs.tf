output "namespace" {
  description = "Namespace where Argo CD is deployed"
  value       = helm_release.argocd.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.argocd.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.argocd.status
}

output "server_service" {
  description = "Argo CD server service name"
  value       = "argocd-server"
}

output "server_url" {
  description = "Internal Argo CD server URL"
  value       = "https://argocd-server.${var.namespace}.svc.cluster.local"
}
