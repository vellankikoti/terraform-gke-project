output "vpa_policy_names" {
  description = "Names of created VPA policies"
  value       = [for vpa in kubernetes_manifest.vpa_policies : vpa.manifest.metadata.name]
}

output "system_vpas_enabled" {
  description = "Whether system VPAs are enabled"
  value       = var.enable_system_vpas
}

output "recommender_config_created" {
  description = "Whether VPA recommender config was created"
  value       = var.create_recommender_config
}
