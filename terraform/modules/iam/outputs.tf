output "workload_identity_emails" {
  description = "Map of workload identity service account emails"
  value       = { for k, v in google_service_account.workload : k => v.email }
}

output "workload_identity_ids" {
  description = "Map of workload identity service account IDs"
  value       = { for k, v in google_service_account.workload : k => v.id }
}

output "cicd_service_account_email" {
  description = "CI/CD service account email"
  value       = var.create_cicd_sa ? google_service_account.cicd[0].email : null
}
