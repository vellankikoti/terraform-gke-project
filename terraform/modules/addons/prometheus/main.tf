###############################################################################
# Prometheus - kube-prometheus-stack Helm Release
# Full monitoring stack: Prometheus, Alertmanager, node-exporter, kube-state-metrics
###############################################################################

resource "helm_release" "prometheus" {
  name             = "prometheus"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = false # CRDs can take time
  cleanup_on_fail  = true

  # Prometheus server configuration
  set {
    name  = "prometheus.prometheusSpec.replicas"
    value = var.prometheus_replicas
  }

  set {
    name  = "prometheus.prometheusSpec.retention"
    value = var.retention
  }

  set {
    name  = "prometheus.prometheusSpec.retentionSize"
    value = var.retention_size
  }

  # Storage for Prometheus
  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.storageClassName"
    value = var.storage_class
  }

  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.accessModes[0]"
    value = "ReadWriteOnce"
  }

  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.resources.requests.storage"
    value = var.storage_size
  }

  # Resource requests for Prometheus
  set {
    name  = "prometheus.prometheusSpec.resources.requests.cpu"
    value = var.resources.requests_cpu
  }

  set {
    name  = "prometheus.prometheusSpec.resources.requests.memory"
    value = var.resources.requests_memory
  }

  set {
    name  = "prometheus.prometheusSpec.resources.limits.memory"
    value = var.resources.limits_memory
  }

  # Alertmanager
  set {
    name  = "alertmanager.enabled"
    value = tostring(var.enable_alertmanager)
  }

  set {
    name  = "alertmanager.alertmanagerSpec.replicas"
    value = var.alertmanager_replicas
  }

  # Disable default Grafana (use separate grafana module)
  set {
    name  = "grafana.enabled"
    value = tostring(var.enable_bundled_grafana)
  }

  # Node exporter
  set {
    name  = "nodeExporter.enabled"
    value = "true"
  }

  # kube-state-metrics
  set {
    name  = "kubeStateMetrics.enabled"
    value = "true"
  }

  # ServiceMonitor for self-monitoring
  set {
    name  = "prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues"
    value = "false"
  }

  set {
    name  = "prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues"
    value = "false"
  }

  # Scrape all namespaces
  set {
    name  = "prometheus.prometheusSpec.serviceMonitorNamespaceSelector"
    value = ""
  }

  # GKE-specific: disable components not available on managed control plane
  set {
    name  = "kubeControllerManager.enabled"
    value = "false"
  }

  set {
    name  = "kubeScheduler.enabled"
    value = "false"
  }

  set {
    name  = "kubeEtcd.enabled"
    value = "false"
  }

  set {
    name  = "kubeProxy.enabled"
    value = "false"
  }

  # Thanos sidecar for long-term storage (optional)
  dynamic "set" {
    for_each = var.enable_thanos_sidecar ? [1] : []
    content {
      name  = "prometheus.prometheusSpec.thanos.enabled"
      value = "true"
    }
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}
