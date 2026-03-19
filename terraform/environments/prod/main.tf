########################################
# Production Environment - Main Configuration
########################################

terraform {
  required_version = ">= 1.5.0"

  backend "gcs" {
    bucket = "myapp-terraform-state"
    prefix = "environments/prod"
  }

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = ">= 2.11"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.23"
    }
  }
}

# -----------------------------------------------------
# Providers
# -----------------------------------------------------

provider "google" {
  project = var.project_id
  region  = var.region
}

data "google_client_config" "default" {}

provider "helm" {
  kubernetes {
    host                   = "https://${module.gke.cluster_endpoint}"
    token                  = data.google_client_config.default.access_token
    cluster_ca_certificate = base64decode(module.gke.cluster_ca_certificate)
  }
}

provider "kubernetes" {
  host                   = "https://${module.gke.cluster_endpoint}"
  token                  = data.google_client_config.default.access_token
  cluster_ca_certificate = base64decode(module.gke.cluster_ca_certificate)
}

# -----------------------------------------------------
# Locals
# -----------------------------------------------------

locals {
  environment  = "prod"
  cluster_name = "${var.project_name}-${local.environment}"

  common_labels = {
    environment = local.environment
    project     = var.project_name
    managed_by  = "terraform"
  }

  # Regional cluster across 3 zones
  zones = [
    "${var.region}-a",
    "${var.region}-b",
    "${var.region}-c",
  ]
}

# -----------------------------------------------------
# VPC Module
# -----------------------------------------------------

module "vpc" {
  source = "../../modules/vpc"

  name_prefix             = local.cluster_name
  project_id              = var.project_id
  region                  = var.region
  cluster_name            = local.cluster_name
  vpc_cidr                = var.vpc_cidr
  pods_cidr               = var.pods_cidr
  services_cidr           = var.services_cidr
  enable_nat              = true
  enable_flow_logs        = true
  create_database_subnets = true
  environment             = local.environment
  labels                  = local.common_labels
}

# -----------------------------------------------------
# GKE Module
# -----------------------------------------------------

module "gke" {
  source = "../../modules/gke"

  cluster_name                  = local.cluster_name
  project_id                    = var.project_id
  region                        = var.region
  vpc_id                        = module.vpc.vpc_self_link
  subnet_id                     = module.vpc.private_subnet_id
  pods_secondary_range_name     = module.vpc.pods_secondary_range_name
  services_secondary_range_name = module.vpc.services_secondary_range_name
  kubernetes_version            = var.kubernetes_version
  release_channel               = "STABLE"
  private_cluster               = true
  master_ipv4_cidr_block        = "172.16.0.0/28"
  master_authorized_networks    = var.master_authorized_networks
  enable_binary_authorization   = true
  enable_secret_encryption      = true
  enable_managed_prometheus     = true
  environment                   = local.environment
  labels                        = local.common_labels

  default_node_pool = {
    name         = "system"
    machine_type = "e2-standard-4"
    min_count    = 3
    max_count    = 10
    node_count   = 3
    disk_size_gb = 100
    disk_type    = "pd-ssd"
    image_type   = "COS_CONTAINERD"
    labels       = {}
    taints       = []
  }

  additional_node_pools = {
    worker = {
      machine_type = "e2-standard-4"
      min_count    = 3
      max_count    = 20
      node_count   = 3
      disk_size_gb = 100
      disk_type    = "pd-ssd"
      image_type   = "COS_CONTAINERD"
      spot         = false
      labels = {
        "workload" = "general"
      }
      taints = []
      tags   = ["worker"]
    }
  }
}

# -----------------------------------------------------
# Addons - Ingress NGINX
# -----------------------------------------------------

module "ingress_nginx" {
  source = "../../modules/addons/ingress-nginx"

  cluster_name  = module.gke.cluster_name
  replica_count = 3
  min_available = 2
}

# -----------------------------------------------------
# Addons - Prometheus (via Helm)
# -----------------------------------------------------

resource "helm_release" "prometheus" {
  name             = "prometheus"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  namespace        = "monitoring"
  create_namespace = true
  version          = "56.6.2"
  timeout          = 600

  set {
    name  = "prometheus.prometheusSpec.replicas"
    value = "2"
  }

  set {
    name  = "alertmanager.enabled"
    value = "true"
  }

  set {
    name  = "alertmanager.alertmanagerSpec.replicas"
    value = "2"
  }

  set {
    name  = "grafana.enabled"
    value = "false"
  }

  set {
    name  = "prometheus.prometheusSpec.retention"
    value = "30d"
  }

  set {
    name  = "prometheus.prometheusSpec.resources.requests.cpu"
    value = "1000m"
  }

  set {
    name  = "prometheus.prometheusSpec.resources.requests.memory"
    value = "2Gi"
  }

  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.resources.requests.storage"
    value = "100Gi"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - Reloader
# -----------------------------------------------------

resource "helm_release" "reloader" {
  name             = "reloader"
  repository       = "https://stakater.github.io/stakater-charts"
  chart            = "reloader"
  namespace        = "reloader"
  create_namespace = true
  version          = "1.0.72"
  timeout          = 300

  set {
    name  = "reloader.watchGlobally"
    value = "true"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - External DNS
# -----------------------------------------------------

resource "helm_release" "external_dns" {
  name             = "external-dns"
  repository       = "https://kubernetes-sigs.github.io/external-dns"
  chart            = "external-dns"
  namespace        = "external-dns"
  create_namespace = true
  version          = "1.14.3"
  timeout          = 300

  set {
    name  = "provider"
    value = "google"
  }

  set {
    name  = "google.project"
    value = var.project_id
  }

  set {
    name  = "policy"
    value = "sync"
  }

  set {
    name  = "sources[0]"
    value = "ingress"
  }

  set {
    name  = "sources[1]"
    value = "service"
  }

  set {
    name  = "replicas"
    value = "2"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - Cert Manager
# -----------------------------------------------------

resource "helm_release" "cert_manager" {
  name             = "cert-manager"
  repository       = "https://charts.jetstack.io"
  chart            = "cert-manager"
  namespace        = "cert-manager"
  create_namespace = true
  version          = "1.14.4"
  timeout          = 600

  set {
    name  = "installCRDs"
    value = "true"
  }

  set {
    name  = "global.leaderElection.namespace"
    value = "cert-manager"
  }

  set {
    name  = "prometheus.enabled"
    value = "true"
  }

  set {
    name  = "replicaCount"
    value = "2"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - Grafana
# -----------------------------------------------------

resource "helm_release" "grafana" {
  name             = "grafana"
  repository       = "https://grafana.github.io/helm-charts"
  chart            = "grafana"
  namespace        = "monitoring"
  create_namespace = true
  version          = "7.3.7"
  timeout          = 600

  set {
    name  = "replicas"
    value = "2"
  }

  set {
    name  = "persistence.enabled"
    value = "true"
  }

  set {
    name  = "persistence.size"
    value = "50Gi"
  }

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
    value = "http://prometheus-kube-prometheus-prometheus.monitoring:9090"
  }

  set {
    name  = "datasources.datasources\\.yaml.datasources[0].access"
    value = "proxy"
  }

  set {
    name  = "datasources.datasources\\.yaml.datasources[0].isDefault"
    value = "true"
  }

  depends_on = [helm_release.prometheus]
}

# -----------------------------------------------------
# Addons - Fluent Bit
# -----------------------------------------------------

resource "helm_release" "fluent_bit" {
  name             = "fluent-bit"
  repository       = "https://fluent.github.io/helm-charts"
  chart            = "fluent-bit"
  namespace        = "logging"
  create_namespace = true
  version          = "0.43.0"
  timeout          = 300

  set {
    name  = "config.outputs"
    value = <<-EOT
      [OUTPUT]
          Name  stdout
          Match *
    EOT
  }

  set {
    name  = "resources.requests.cpu"
    value = "100m"
  }

  set {
    name  = "resources.requests.memory"
    value = "128Mi"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - OpenTelemetry Collector
# -----------------------------------------------------

resource "helm_release" "otel_collector" {
  name             = "otel-collector"
  repository       = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart            = "opentelemetry-collector"
  namespace        = "observability"
  create_namespace = true
  version          = "0.82.0"
  timeout          = 300

  set {
    name  = "mode"
    value = "deployment"
  }

  set {
    name  = "replicaCount"
    value = "2"
  }

  set {
    name  = "resources.requests.cpu"
    value = "200m"
  }

  set {
    name  = "resources.requests.memory"
    value = "512Mi"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - Argo CD
# -----------------------------------------------------

resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  namespace        = "argocd"
  create_namespace = true
  version          = "6.7.3"
  timeout          = 600

  set {
    name  = "server.replicas"
    value = "2"
  }

  set {
    name  = "controller.replicas"
    value = "1"
  }

  set {
    name  = "repoServer.replicas"
    value = "2"
  }

  set {
    name  = "applicationSet.replicas"
    value = "2"
  }

  set {
    name  = "server.autoscaling.enabled"
    value = "true"
  }

  set {
    name  = "server.autoscaling.minReplicas"
    value = "2"
  }

  set {
    name  = "server.autoscaling.maxReplicas"
    value = "5"
  }

  set {
    name  = "configs.params.server\\.insecure"
    value = "true"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - External Secrets Operator
# -----------------------------------------------------

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  namespace        = "external-secrets"
  create_namespace = true
  version          = "0.9.13"
  timeout          = 600

  set {
    name  = "installCRDs"
    value = "true"
  }

  set {
    name  = "replicaCount"
    value = "2"
  }

  set {
    name  = "webhook.replicaCount"
    value = "2"
  }

  set {
    name  = "certController.replicaCount"
    value = "2"
  }

  depends_on = [module.gke]
}

# -----------------------------------------------------
# Addons - Config Connector
# -----------------------------------------------------

resource "helm_release" "config_connector" {
  name             = "config-connector"
  repository       = "oci://us-docker.pkg.dev/gke-release/charts"
  chart            = "config-connector-operator"
  namespace        = "cnrm-system"
  create_namespace = true
  version          = "0.0.1"
  timeout          = 600

  depends_on = [module.gke]
}

resource "kubernetes_manifest" "config_connector_context" {
  manifest = {
    apiVersion = "core.cnrm.cloud.google.com/v1beta1"
    kind       = "ConfigConnectorContext"
    metadata = {
      name      = "configconnectorcontext.core.cnrm.cloud.google.com"
      namespace = "cnrm-system"
    }
    spec = {
      googleServiceAccount = "${local.cluster_name}-cnrm@${var.project_id}.iam.gserviceaccount.com"
    }
  }

  depends_on = [helm_release.config_connector]
}
