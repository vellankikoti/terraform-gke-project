###############################################################################
# Grafana - Helm Release with Prometheus Data Source
# Visualization and dashboarding platform
###############################################################################

resource "helm_release" "grafana" {
  name             = "grafana"
  repository       = "https://grafana.github.io/helm-charts"
  chart            = "grafana"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # Replicas
  set {
    name  = "replicas"
    value = var.replica_count
  }

  # Admin credentials (use existing secret in production)
  set {
    name  = "adminUser"
    value = var.admin_user
  }

  set_sensitive {
    name  = "adminPassword"
    value = var.admin_password
  }

  # Persistence
  set {
    name  = "persistence.enabled"
    value = tostring(var.persistence_enabled)
  }

  set {
    name  = "persistence.storageClassName"
    value = var.storage_class
  }

  set {
    name  = "persistence.size"
    value = var.storage_size
  }

  # Prometheus data source
  set {
    name  = "datasources.datasources\\.yaml.apiVersion"
    value = "1"
  }

  set {
    name  = "datasources.datasources\\.yaml.datasources[0].name"
    value = "Prometheus"
  }

  set {
    name  = "datasources.datasources\\.yaml.datasources[0].type"
    value = "prometheus"
  }

  set {
    name  = "datasources.datasources\\.yaml.datasources[0].url"
    value = var.prometheus_url
  }

  set {
    name  = "datasources.datasources\\.yaml.datasources[0].access"
    value = "proxy"
  }

  set {
    name  = "datasources.datasources\\.yaml.datasources[0].isDefault"
    value = "true"
  }

  # Service configuration
  set {
    name  = "service.type"
    value = var.service_type
  }

  # Ingress
  set {
    name  = "ingress.enabled"
    value = tostring(var.ingress_enabled)
  }

  dynamic "set" {
    for_each = var.ingress_enabled ? [1] : []
    content {
      name  = "ingress.ingressClassName"
      value = var.ingress_class_name
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_host != "" ? [1] : []
    content {
      name  = "ingress.hosts[0]"
      value = var.ingress_host
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_tls_secret != "" ? [1] : []
    content {
      name  = "ingress.tls[0].secretName"
      value = var.ingress_tls_secret
    }
  }

  dynamic "set" {
    for_each = var.ingress_enabled && var.ingress_host != "" && var.ingress_tls_secret != "" ? [1] : []
    content {
      name  = "ingress.tls[0].hosts[0]"
      value = var.ingress_host
    }
  }

  # Dashboard provisioning
  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.apiVersion"
    value = "1"
  }

  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.providers[0].name"
    value = "default"
  }

  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.providers[0].orgId"
    value = "1"
  }

  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.providers[0].folder"
    value = ""
  }

  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.providers[0].type"
    value = "file"
  }

  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.providers[0].disableDeletion"
    value = "false"
  }

  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.providers[0].editable"
    value = "true"
  }

  set {
    name  = "dashboardProviders.dashboardproviders\\.yaml.providers[0].options.path"
    value = "/var/lib/grafana/dashboards/default"
  }

  # Community dashboards from grafana.com
  dynamic "set" {
    for_each = var.dashboard_ids
    content {
      name  = "dashboardsConfigMaps.${set.key}"
      value = set.value
    }
  }

  # Sidecar for dashboard/datasource auto-discovery
  set {
    name  = "sidecar.dashboards.enabled"
    value = "true"
  }

  set {
    name  = "sidecar.dashboards.searchNamespace"
    value = "ALL"
  }

  set {
    name  = "sidecar.datasources.enabled"
    value = "true"
  }

  # Resources
  set {
    name  = "resources.requests.cpu"
    value = "100m"
  }

  set {
    name  = "resources.requests.memory"
    value = "128Mi"
  }

  set {
    name  = "resources.limits.memory"
    value = "512Mi"
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}
