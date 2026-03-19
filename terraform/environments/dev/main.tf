########################################
# Dev Environment - Main Configuration
########################################

terraform {
  required_version = ">= 1.5.0"

  backend "gcs" {
    bucket = "myapp-terraform-state"
    prefix = "environments/dev"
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
  environment  = "dev"
  cluster_name = "${var.project_name}-${local.environment}"

  common_labels = {
    environment = local.environment
    project     = var.project_name
    managed_by  = "terraform"
  }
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
  enable_flow_logs        = false
  create_database_subnets = false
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
  release_channel               = "REGULAR"
  private_cluster               = false
  master_authorized_networks    = var.master_authorized_networks
  environment                   = local.environment
  labels                        = local.common_labels

  default_node_pool = {
    name         = "system"
    machine_type = "e2-standard-2"
    min_count    = 1
    max_count    = 3
    node_count   = 2
    disk_size_gb = 50
    disk_type    = "pd-standard"
    image_type   = "COS_CONTAINERD"
    labels       = {}
    taints       = []
  }

  additional_node_pools = {
    spot = {
      machine_type = "e2-standard-2"
      min_count    = 0
      max_count    = 5
      node_count   = 1
      disk_size_gb = 50
      disk_type    = "pd-standard"
      image_type   = "COS_CONTAINERD"
      spot         = true
      labels = {
        "cloud.google.com/gke-spot" = "true"
      }
      taints = [{
        key    = "cloud.google.com/gke-spot"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]
      tags = ["spot"]
    }
  }
}

# -----------------------------------------------------
# Addons - Ingress NGINX
# -----------------------------------------------------

module "ingress_nginx" {
  source = "../../modules/addons/ingress-nginx"

  cluster_name  = module.gke.cluster_name
  replica_count = 1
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
    value = "1"
  }

  set {
    name  = "alertmanager.enabled"
    value = "false"
  }

  set {
    name  = "grafana.enabled"
    value = "false"
  }

  set {
    name  = "prometheus.prometheusSpec.retention"
    value = "3d"
  }

  set {
    name  = "prometheus.prometheusSpec.resources.requests.cpu"
    value = "200m"
  }

  set {
    name  = "prometheus.prometheusSpec.resources.requests.memory"
    value = "512Mi"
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
