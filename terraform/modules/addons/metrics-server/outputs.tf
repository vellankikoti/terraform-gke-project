output "namespace" {
  description = "Namespace containing HPA/VPA configuration"
  value       = var.namespace
}

output "hpa_config_name" {
  description = "Name of the HPA configuration ConfigMap"
  value       = kubernetes_config_map_v1.hpa_config.metadata[0].name
}

output "vpa_enabled" {
  description = "Whether VPA configuration is enabled"
  value       = var.enable_vpa_config
}
