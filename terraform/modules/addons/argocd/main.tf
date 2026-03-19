###############################################################################
# Argo CD - GitOps Continuous Delivery
# Declarative, GitOps-based continuous delivery tool for Kubernetes
###############################################################################

resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # HA mode
  set {
    name  = "controller.replicas"
    value = var.ha_enabled ? 2 : 1
  }

  set {
    name  = "server.replicas"
    value = var.ha_enabled ? 2 : 1
  }

  set {
    name  = "repoServer.replicas"
    value = var.ha_enabled ? 2 : 1
  }

  set {
    name  = "applicationSet.replicas"
    value = var.ha_enabled ? 2 : 1
  }

  # Server service type
  set {
    name  = "server.service.type"
    value = var.server_service_type
  }

  # Ingress configuration
  set {
    name  = "server.ingress.enabled"
    value = tostring(var.ingress_enabled)
  }

  dynamic "set" {
    for_each = var.ingress_enabled ? [1] : []
    content {
      name  = "server.ingress.ingressClassName"
      value = var.ingress_class_name
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.server_host != "" ? [1] : []
    content {
      name  = "server.ingress.hosts[0]"
      value = var.server_host
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_tls_secret != "" ? [1] : []
    content {
      name  = "server.ingress.tls[0].secretName"
      value = var.ingress_tls_secret
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.server_host != "" && var.ingress_tls_secret != "" ? [1] : []
    content {
      name  = "server.ingress.tls[0].hosts[0]"
      value = var.server_host
    }
  }

  # Disable TLS on server (let ingress handle it)
  set {
    name  = "server.extraArgs[0]"
    value = "--insecure"
  }

  # Admin password (bcrypt hash)
  dynamic "set_sensitive" {
    for_each = var.admin_password_bcrypt != "" ? [var.admin_password_bcrypt] : []
    content {
      name  = "configs.secret.argocdServerAdminPassword"
      value = set_sensitive.value
    }
  }

  # Repository credentials
  dynamic "set_sensitive" {
    for_each = var.repo_credentials
    content {
      name  = "configs.repositories.${set_sensitive.key}.url"
      value = set_sensitive.value.url
    }
  }

  # Notifications
  set {
    name  = "notifications.enabled"
    value = tostring(var.enable_notifications)
  }

  # Metrics
  set {
    name  = "controller.metrics.enabled"
    value = tostring(var.enable_metrics)
  }

  set {
    name  = "controller.metrics.serviceMonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  set {
    name  = "server.metrics.enabled"
    value = tostring(var.enable_metrics)
  }

  set {
    name  = "server.metrics.serviceMonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  set {
    name  = "repoServer.metrics.enabled"
    value = tostring(var.enable_metrics)
  }

  set {
    name  = "repoServer.metrics.serviceMonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  # Resource limits
  set {
    name  = "controller.resources.requests.cpu"
    value = "250m"
  }

  set {
    name  = "controller.resources.requests.memory"
    value = "256Mi"
  }

  set {
    name  = "controller.resources.limits.memory"
    value = "1Gi"
  }

  set {
    name  = "server.resources.requests.cpu"
    value = "50m"
  }

  set {
    name  = "server.resources.requests.memory"
    value = "64Mi"
  }

  set {
    name  = "server.resources.limits.memory"
    value = "256Mi"
  }

  set {
    name  = "repoServer.resources.requests.cpu"
    value = "100m"
  }

  set {
    name  = "repoServer.resources.requests.memory"
    value = "128Mi"
  }

  set {
    name  = "repoServer.resources.limits.memory"
    value = "512Mi"
  }

  # Dex (SSO) configuration
  set {
    name  = "dex.enabled"
    value = tostring(var.enable_dex)
  }

  # ApplicationSet controller
  set {
    name  = "applicationSet.enabled"
    value = "true"
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}

# Argo CD default project
resource "kubernetes_manifest" "default_project" {
  count = var.create_default_project ? 1 : 0

  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "AppProject"
    metadata = {
      name      = "default"
      namespace = var.namespace
    }
    spec = {
      description = "Default project"
      sourceRepos = var.default_project_source_repos
      destinations = [
        for dest in var.default_project_destinations : {
          server    = dest.server
          namespace = dest.namespace
        }
      ]
      clusterResourceWhitelist = [
        {
          group = "*"
          kind  = "*"
        }
      ]
      namespaceResourceWhitelist = [
        {
          group = "*"
          kind  = "*"
        }
      ]
    }
  }

  depends_on = [helm_release.argocd]
}
