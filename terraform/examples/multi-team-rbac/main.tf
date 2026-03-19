# =============================================================================
# Example: Multi-Team RBAC on GKE
# =============================================================================
# Namespace isolation with Kubernetes RBAC and GCP IAM for multiple teams.
# =============================================================================

terraform {
  required_version = ">= 1.6.0"
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.23"
    }
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0.0"
    }
  }
}

variable "project_id" { type = string }

variable "teams" {
  type = map(object({
    namespace   = string
    cpu_limit   = string
    mem_limit   = string
    pod_limit   = number
  }))
  default = {
    frontend = {
      namespace = "team-frontend"
      cpu_limit = "4"
      mem_limit = "8Gi"
      pod_limit = 20
    }
    backend = {
      namespace = "team-backend"
      cpu_limit = "8"
      mem_limit = "16Gi"
      pod_limit = 40
    }
    data = {
      namespace = "team-data"
      cpu_limit = "16"
      mem_limit = "32Gi"
      pod_limit = 30
    }
  }
}

resource "kubernetes_namespace" "team" {
  for_each = var.teams
  metadata {
    name   = each.value.namespace
    labels = { team = each.key, managed-by = "terraform" }
  }
}

resource "kubernetes_resource_quota" "team" {
  for_each = var.teams
  metadata {
    name      = "${each.key}-quota"
    namespace = kubernetes_namespace.team[each.key].metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"    = each.value.cpu_limit
      "requests.memory" = each.value.mem_limit
      "limits.cpu"      = each.value.cpu_limit
      "limits.memory"   = each.value.mem_limit
      pods              = each.value.pod_limit
    }
  }
}

resource "kubernetes_limit_range" "team" {
  for_each = var.teams
  metadata {
    name      = "${each.key}-limits"
    namespace = kubernetes_namespace.team[each.key].metadata[0].name
  }
  spec {
    limit {
      type = "Container"
      default          = { cpu = "500m", memory = "512Mi" }
      default_request  = { cpu = "100m", memory = "128Mi" }
    }
  }
}

resource "kubernetes_role" "team_developer" {
  for_each = var.teams
  metadata {
    name      = "${each.key}-developer"
    namespace = kubernetes_namespace.team[each.key].metadata[0].name
  }
  rule {
    api_groups = ["", "apps", "batch"]
    resources  = ["pods", "deployments", "services", "configmaps", "secrets", "jobs", "cronjobs"]
    verbs      = ["get", "list", "watch", "create", "update", "patch", "delete"]
  }
  rule {
    api_groups = [""]
    resources  = ["pods/log", "pods/exec"]
    verbs      = ["get", "create"]
  }
}

resource "kubernetes_network_policy" "team_isolation" {
  for_each = var.teams
  metadata {
    name      = "default-deny-ingress"
    namespace = kubernetes_namespace.team[each.key].metadata[0].name
  }
  spec {
    pod_selector {}
    ingress {
      from {
        namespace_selector {
          match_labels = { team = each.key }
        }
      }
      from {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "ingress-nginx" }
        }
      }
    }
    policy_types = ["Ingress"]
  }
}

output "team_namespaces" {
  value = { for k, v in kubernetes_namespace.team : k => v.metadata[0].name }
}
