###############################################################################
# Reloader - ConfigMap/Secret Change Detection
# Automatically triggers rolling updates when ConfigMaps or Secrets change
###############################################################################

resource "helm_release" "reloader" {
  name             = "reloader"
  repository       = "https://stakater.github.io/stakater-charts"
  chart            = "reloader"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # Reloader settings
  set {
    name  = "reloader.watchGlobally"
    value = tostring(var.watch_globally)
  }

  set {
    name  = "reloader.isArgoRollouts"
    value = tostring(var.argo_rollouts_support)
  }

  # Reload strategy
  set {
    name  = "reloader.reloadStrategy"
    value = var.reload_strategy
  }

  # Resource discovery
  set {
    name  = "reloader.readOnlyRootFileSystem"
    value = "true"
  }

  set {
    name  = "reloader.isOpenshift"
    value = "false"
  }

  # Namespaces to ignore
  dynamic "set" {
    for_each = var.namespaces_to_ignore
    content {
      name  = "reloader.namespaceSelector"
      value = set.value
    }
  }

  # Log format
  set {
    name  = "reloader.logFormat"
    value = var.log_format
  }

  # Reload on create
  set {
    name  = "reloader.reloadOnCreate"
    value = tostring(var.reload_on_create)
  }

  # Sync after restart
  set {
    name  = "reloader.syncAfterRestart"
    value = tostring(var.sync_after_restart)
  }

  # Prometheus metrics
  set {
    name  = "reloader.serviceMonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  # Resources
  set {
    name  = "reloader.deployment.resources.requests.cpu"
    value = var.resources.requests_cpu
  }

  set {
    name  = "reloader.deployment.resources.requests.memory"
    value = var.resources.requests_memory
  }

  set {
    name  = "reloader.deployment.resources.limits.cpu"
    value = var.resources.limits_cpu
  }

  set {
    name  = "reloader.deployment.resources.limits.memory"
    value = var.resources.limits_memory
  }

  # Pod security
  set {
    name  = "reloader.deployment.securityContext.runAsNonRoot"
    value = "true"
  }

  set {
    name  = "reloader.deployment.securityContext.runAsUser"
    value = "65534"
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}
