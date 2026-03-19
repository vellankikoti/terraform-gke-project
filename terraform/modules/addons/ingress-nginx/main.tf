###############################################################################
# Ingress NGINX Controller - Helm Release
# Deploys the NGINX Ingress Controller with GCP Load Balancer annotations
###############################################################################

resource "helm_release" "ingress_nginx" {
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # Controller replica count for HA
  set {
    name  = "controller.replicaCount"
    value = var.replica_count
  }

  # Use GCP Network Load Balancer (L4) by default
  set {
    name  = "controller.service.type"
    value = "LoadBalancer"
  }

  # GCP Load Balancer annotations
  set {
    name  = "controller.service.annotations.cloud\\.google\\.com/l4-rbs"
    value = "enabled"
  }

  # Use regional external static IP if provided
  dynamic "set" {
    for_each = var.load_balancer_ip != "" ? [var.load_balancer_ip] : []
    content {
      name  = "controller.service.loadBalancerIP"
      value = set.value
    }
  }

  # Enable Proxy Protocol for real client IPs
  set {
    name  = "controller.config.use-proxy-protocol"
    value = tostring(var.enable_proxy_protocol)
  }

  # Pod Disruption Budget
  set {
    name  = "controller.minAvailable"
    value = var.min_available
  }

  # Resource requests and limits
  set {
    name  = "controller.resources.requests.cpu"
    value = var.resources.requests_cpu
  }

  set {
    name  = "controller.resources.requests.memory"
    value = var.resources.requests_memory
  }

  set {
    name  = "controller.resources.limits.cpu"
    value = var.resources.limits_cpu
  }

  set {
    name  = "controller.resources.limits.memory"
    value = var.resources.limits_memory
  }

  # Topology spread constraints for HA
  set {
    name  = "controller.topologySpreadConstraints[0].maxSkew"
    value = "1"
  }

  set {
    name  = "controller.topologySpreadConstraints[0].topologyKey"
    value = "topology.kubernetes.io/zone"
  }

  set {
    name  = "controller.topologySpreadConstraints[0].whenUnsatisfiable"
    value = "DoNotSchedule"
  }

  set {
    name  = "controller.topologySpreadConstraints[0].labelSelector.matchLabels.app\\.kubernetes\\.io/name"
    value = "ingress-nginx"
  }

  # Metrics for Prometheus
  set {
    name  = "controller.metrics.enabled"
    value = tostring(var.enable_metrics)
  }

  set {
    name  = "controller.metrics.serviceMonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  # Default SSL certificate
  dynamic "set" {
    for_each = var.default_ssl_certificate != "" ? [var.default_ssl_certificate] : []
    content {
      name  = "controller.extraArgs.default-ssl-certificate"
      value = set.value
    }
  }

  # Admission webhooks
  set {
    name  = "controller.admissionWebhooks.enabled"
    value = "true"
  }

  values = var.helm_values != "" ? [var.helm_values] : []
}
