output "namespace" {
  description = "Namespace where Prometheus is deployed"
  value       = helm_release.prometheus.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.prometheus.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.prometheus.status
}

output "prometheus_service" {
  description = "Prometheus server service name for internal access"
  value       = "prometheus-kube-prometheus-prometheus"
}

output "prometheus_url" {
  description = "Internal Prometheus URL"
  value       = "http://prometheus-kube-prometheus-prometheus.${var.namespace}.svc.cluster.local:9090"
}

output "alertmanager_url" {
  description = "Internal Alertmanager URL"
  value       = var.enable_alertmanager ? "http://prometheus-kube-prometheus-alertmanager.${var.namespace}.svc.cluster.local:9093" : null
}
