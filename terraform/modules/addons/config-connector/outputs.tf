output "configured_namespaces" {
  description = "Namespaces configured with Config Connector contexts"
  value       = [for ctx in var.connector_contexts : ctx.namespace]
}

output "cluster_mode" {
  description = "Config Connector mode"
  value       = var.configure_cluster_mode ? var.cluster_mode : "namespaced"
}

output "service_accounts" {
  description = "Map of namespaces to their Google service accounts"
  value       = { for ctx in var.connector_contexts : ctx.namespace => ctx.google_service_account }
}
