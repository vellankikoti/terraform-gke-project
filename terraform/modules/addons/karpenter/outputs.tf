output "strategy" {
  description = "Active autoscaling strategy (nap or karpenter)"
  value       = var.use_karpenter ? "karpenter" : (var.use_nap ? "nap" : "none")
}

output "namespace" {
  description = "Namespace where Karpenter is deployed (if used)"
  value       = var.use_karpenter ? helm_release.karpenter[0].namespace : null
}

output "release_name" {
  description = "Helm release name (if Karpenter is used)"
  value       = var.use_karpenter ? helm_release.karpenter[0].name : null
}

output "release_status" {
  description = "Status of the Helm release (if Karpenter is used)"
  value       = var.use_karpenter ? helm_release.karpenter[0].status : null
}

output "nap_enabled" {
  description = "Whether NAP is enabled"
  value       = var.use_nap
}
