output "vpc_id" {
  description = "VPC network ID"
  value       = google_compute_network.main.id
}

output "vpc_name" {
  description = "VPC network name"
  value       = google_compute_network.main.name
}

output "vpc_self_link" {
  description = "VPC self link"
  value       = google_compute_network.main.self_link
}

output "public_subnet_id" {
  description = "Public subnet ID"
  value       = google_compute_subnetwork.public.id
}

output "public_subnet_name" {
  description = "Public subnet name"
  value       = google_compute_subnetwork.public.name
}

output "private_subnet_id" {
  description = "Private subnet ID (for GKE nodes)"
  value       = google_compute_subnetwork.private.id
}

output "private_subnet_name" {
  description = "Private subnet name"
  value       = google_compute_subnetwork.private.name
}

output "database_subnet_id" {
  description = "Database subnet ID"
  value       = var.create_database_subnets ? google_compute_subnetwork.database[0].id : null
}

output "pods_secondary_range_name" {
  description = "Name of the secondary IP range for pods"
  value       = "pods"
}

output "services_secondary_range_name" {
  description = "Name of the secondary IP range for services"
  value       = "services"
}

output "router_name" {
  description = "Cloud Router name"
  value       = var.enable_nat ? google_compute_router.main[0].name : null
}

output "nat_name" {
  description = "Cloud NAT name"
  value       = var.enable_nat ? google_compute_router_nat.main[0].name : null
}
