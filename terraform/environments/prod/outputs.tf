########################################
# Production Environment - Outputs
########################################

output "cluster_name" {
  description = "GKE cluster name"
  value       = module.gke.cluster_name
}

output "cluster_endpoint" {
  description = "GKE cluster endpoint"
  value       = module.gke.cluster_endpoint
  sensitive   = true
}

output "kubeconfig_command" {
  description = "Command to configure kubectl for this cluster"
  value       = module.gke.kubeconfig_command
}

output "vpc_name" {
  description = "VPC network name"
  value       = module.vpc.vpc_name
}
