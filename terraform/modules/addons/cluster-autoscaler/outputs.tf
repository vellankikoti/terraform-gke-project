output "nap_enabled" {
  description = "Whether Node Auto-Provisioning is enabled"
  value       = var.enable_nap
}

output "autoscaling_profile" {
  description = "The active autoscaling profile"
  value       = var.autoscaling_profile
}

output "resource_limits" {
  description = "Configured resource limits for NAP"
  value       = var.resource_limits
}
