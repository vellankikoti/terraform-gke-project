# Terraform + Helm + Kubernetes Integration on GKE

## Table of Contents
1. [Provider Setup for GKE](#provider-setup-for-gke)
2. [Authentication Flow](#authentication-flow)
3. [Kubernetes Provider with GKE](#kubernetes-provider-with-gke)
4. [Helm Provider with GKE](#helm-provider-with-gke)
5. [Deploying Helm Charts](#deploying-helm-charts)
6. [Gateway API on GKE](#gateway-api-on-gke)
7. [Managed Prometheus and Monitoring](#managed-prometheus-and-monitoring)
8. [Ingress and Load Balancing](#ingress-and-load-balancing)
9. [Managing Kubernetes Resources with Terraform](#managing-kubernetes-resources-with-terraform)
10. [Common Patterns and Best Practices](#common-patterns-and-best-practices)

---

## Provider Setup for GKE

### The Authentication Challenge

When Terraform creates a GKE cluster, it needs to then deploy Helm charts and Kubernetes
resources to that same cluster. This creates a chicken-and-egg problem: the cluster does
not exist when Terraform starts, so the Kubernetes/Helm providers cannot be configured
statically.

### Solution: google_client_config Data Source

GKE solves this with a dynamic authentication pattern using the `google_client_config`
data source:

```hcl
# Get the current GCP access token and project info
data "google_client_config" "default" {}

# Configure the Kubernetes provider using GKE cluster info
provider "kubernetes" {
  host                   = "https://${google_container_cluster.primary.endpoint}"
  token                  = data.google_client_config.default.access_token
  cluster_ca_certificate = base64decode(
    google_container_cluster.primary.master_auth[0].cluster_ca_certificate
  )
}

# Configure the Helm provider the same way
provider "helm" {
  kubernetes {
    host                   = "https://${google_container_cluster.primary.endpoint}"
    token                  = data.google_client_config.default.access_token
    cluster_ca_certificate = base64decode(
      google_container_cluster.primary.master_auth[0].cluster_ca_certificate
    )
  }
}
```

### Important: Token Expiration

The `google_client_config` access token expires after 1 hour. For long-running Terraform
applies (common with large GKE deployments), you may need to re-authenticate. Terraform
handles this automatically by refreshing the token during apply.

---

## Authentication Flow

### How the Token Flow Works

```
1. terraform apply starts
2. google provider authenticates to GCP
   (Application Default Credentials / Service Account / Workload Identity Federation)
3. google_container_cluster.primary is created (10-15 minutes)
4. data.google_client_config.default reads the current access token
5. kubernetes/helm providers use:
   - cluster endpoint from the google_container_cluster resource
   - CA certificate from the google_container_cluster resource
   - access token from google_client_config
6. Helm charts and Kubernetes resources are deployed
```

### CI/CD Authentication with Workload Identity Federation

For GitHub Actions, use Workload Identity Federation instead of service account keys:

```hcl
# In your Terraform configuration
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github-pool"
  display_name              = "GitHub Actions Pool"
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-provider"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.actor"      = "assertion.actor"
  }

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }

  attribute_condition = "assertion.repository == '${var.github_org}/${var.github_repo}'"
}
```

```yaml
# .github/workflows/terraform.yml
jobs:
  terraform:
    permissions:
      id-token: write
      contents: read

    steps:
      - uses: google-github-actions/auth@v2
        with:
          workload_identity_provider: projects/123456/locations/global/workloadIdentityPools/github-pool/providers/github-provider
          service_account: terraform@my-project.iam.gserviceaccount.com

      - uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: 1.7.0

      - run: terraform init
      - run: terraform plan
```

---

## Kubernetes Provider with GKE

### Creating Namespaces

```hcl
resource "kubernetes_namespace" "app_namespaces" {
  for_each = toset(var.namespaces)

  metadata {
    name = each.value

    labels = {
      environment = var.environment
      managed_by  = "terraform"
    }

    annotations = {
      "cnrm.cloud.google.com/project-id" = var.project_id
    }
  }

  depends_on = [google_container_node_pool.general]
}
```

### Creating ResourceQuotas

```hcl
resource "kubernetes_resource_quota" "namespace_quota" {
  for_each = var.namespace_quotas

  metadata {
    name      = "resource-quota"
    namespace = each.key
  }

  spec {
    hard = {
      "requests.cpu"    = each.value.cpu_request
      "requests.memory" = each.value.memory_request
      "limits.cpu"      = each.value.cpu_limit
      "limits.memory"   = each.value.memory_limit
      "pods"            = each.value.max_pods
    }
  }

  depends_on = [kubernetes_namespace.app_namespaces]
}
```

### Creating NetworkPolicies

```hcl
resource "kubernetes_network_policy" "default_deny" {
  for_each = toset(var.namespaces)

  metadata {
    name      = "default-deny-all"
    namespace = each.value
  }

  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]
  }

  depends_on = [kubernetes_namespace.app_namespaces]
}

resource "kubernetes_network_policy" "allow_dns" {
  for_each = toset(var.namespaces)

  metadata {
    name      = "allow-dns"
    namespace = each.value
  }

  spec {
    pod_selector {}
    policy_types = ["Egress"]

    egress {
      ports {
        protocol = "UDP"
        port     = "53"
      }
      ports {
        protocol = "TCP"
        port     = "53"
      }
    }
  }

  depends_on = [kubernetes_namespace.app_namespaces]
}
```

---

## Helm Provider with GKE

### Helm Release Resource

The `helm_release` resource deploys Helm charts to the GKE cluster:

```hcl
resource "helm_release" "nginx_ingress" {
  name       = "ingress-nginx"
  repository = "https://kubernetes.github.io/ingress-nginx"
  chart      = "ingress-nginx"
  version    = "4.9.0"
  namespace  = "ingress-nginx"

  create_namespace = true

  # Values as a set of key-value pairs
  set {
    name  = "controller.replicaCount"
    value = var.environment == "prod" ? "3" : "1"
  }

  set {
    name  = "controller.service.type"
    value = "LoadBalancer"
  }

  set {
    name  = "controller.service.annotations.cloud\\.google\\.com/load-balancer-type"
    value = "Internal"
  }

  set {
    name  = "controller.metrics.enabled"
    value = "true"
  }

  # Values from a YAML file
  values = [
    templatefile("${path.module}/values/nginx-ingress.yaml", {
      environment  = var.environment
      replica_count = var.environment == "prod" ? 3 : 1
    })
  ]

  # Wait for the deployment to be ready
  wait    = true
  timeout = 600  # 10 minutes

  depends_on = [google_container_node_pool.general]
}
```

### Using Values Files

```yaml
# values/nginx-ingress.yaml
controller:
  replicaCount: ${replica_count}

  resources:
    requests:
      cpu: 100m
      memory: 128Mi
    limits:
      cpu: 500m
      memory: 256Mi

  nodeSelector:
    cloud.google.com/gke-nodepool: general

  tolerations: []

  affinity:
    podAntiAffinity:
      preferredDuringSchedulingIgnoredDuringExecution:
        - weight: 100
          podAffinityTerm:
            labelSelector:
              matchExpressions:
                - key: app.kubernetes.io/name
                  operator: In
                  values:
                    - ingress-nginx
            topologyKey: topology.kubernetes.io/zone

  service:
    annotations:
      cloud.google.com/neg: '{"ingress": true}'

  metrics:
    enabled: true
    serviceMonitor:
      enabled: true
```

---

## Deploying Helm Charts

### cert-manager

```hcl
resource "helm_release" "cert_manager" {
  name       = "cert-manager"
  repository = "https://charts.jetstack.io"
  chart      = "cert-manager"
  version    = "1.14.0"
  namespace  = "cert-manager"

  create_namespace = true

  set {
    name  = "installCRDs"
    value = "true"
  }

  set {
    name  = "global.leaderElection.namespace"
    value = "cert-manager"
  }

  # Enable Workload Identity for DNS01 challenges
  set {
    name  = "serviceAccount.annotations.iam\\.gke\\.io/gcp-service-account"
    value = google_service_account.cert_manager.email
  }

  depends_on = [google_container_node_pool.general]
}
```

### external-dns

```hcl
resource "helm_release" "external_dns" {
  name       = "external-dns"
  repository = "https://kubernetes-sigs.github.io/external-dns"
  chart      = "external-dns"
  version    = "1.14.0"
  namespace  = "external-dns"

  create_namespace = true

  set {
    name  = "provider"
    value = "google"
  }

  set {
    name  = "google.project"
    value = var.project_id
  }

  set {
    name  = "domainFilters[0]"
    value = var.domain_name
  }

  set {
    name  = "serviceAccount.annotations.iam\\.gke\\.io/gcp-service-account"
    value = google_service_account.external_dns.email
  }

  set {
    name  = "policy"
    value = "sync"
  }

  depends_on = [google_container_node_pool.general]
}
```

### Prometheus Stack (kube-prometheus-stack)

```hcl
resource "helm_release" "prometheus" {
  name       = "kube-prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = "56.0.0"
  namespace  = "monitoring"

  create_namespace = true

  values = [
    templatefile("${path.module}/values/prometheus.yaml", {
      environment     = var.environment
      grafana_domain  = "grafana.${var.domain_name}"
      storage_class   = "premium-rwo"
      retention       = var.environment == "prod" ? "30d" : "7d"
      storage_size    = var.environment == "prod" ? "100Gi" : "20Gi"
    })
  ]

  timeout = 900  # 15 minutes -- this chart is large

  depends_on = [google_container_node_pool.general]
}
```

---

## Gateway API on GKE

### What is Gateway API?

Gateway API is the next-generation Kubernetes API for traffic management, replacing
the Ingress resource. GKE has native support for Gateway API through Google Cloud
Load Balancers.

### Enabling Gateway API

```hcl
resource "google_container_cluster" "primary" {
  provider = google-beta
  name     = "primary"
  location = var.region

  gateway_api_config {
    channel = "CHANNEL_STANDARD"
  }
}
```

### Gateway API Resources via Terraform

```hcl
# Create a GatewayClass (GKE provides these automatically)
# gke-l7-global-external-managed  -> Global external Application Load Balancer
# gke-l7-regional-external-managed -> Regional external Application Load Balancer
# gke-l7-rilb                      -> Internal Application Load Balancer
# gke-l7-gxlb                     -> Classic Application Load Balancer

# Create a Gateway
resource "kubernetes_manifest" "gateway" {
  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "Gateway"
    metadata = {
      name      = "external-gateway"
      namespace = "default"
      annotations = {
        "networking.gke.io/certmap" = var.certificate_map_name
      }
    }
    spec = {
      gatewayClassName = "gke-l7-global-external-managed"
      listeners = [
        {
          name     = "https"
          protocol = "HTTPS"
          port     = 443
          tls = {
            mode = "Terminate"
            certificateRefs = [{
              kind = "Secret"
              name = "tls-cert"
            }]
          }
          allowedRoutes = {
            namespaces = {
              from = "All"
            }
          }
        }
      ]
    }
  }

  depends_on = [google_container_node_pool.general]
}

# Create an HTTPRoute
resource "kubernetes_manifest" "http_route" {
  manifest = {
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "HTTPRoute"
    metadata = {
      name      = "app-route"
      namespace = "production"
    }
    spec = {
      parentRefs = [{
        name      = "external-gateway"
        namespace = "default"
      }]
      hostnames = ["app.${var.domain_name}"]
      rules = [
        {
          matches = [{
            path = {
              type  = "PathPrefix"
              value = "/api"
            }
          }]
          backendRefs = [{
            name = "api-service"
            port = 8080
          }]
        },
        {
          matches = [{
            path = {
              type  = "PathPrefix"
              value = "/"
            }
          }]
          backendRefs = [{
            name = "frontend-service"
            port = 80
          }]
        }
      ]
    }
  }
}
```

### Gateway API vs Ingress

| Feature | Ingress | Gateway API |
|---------|---------|-------------|
| Traffic splitting | No | Yes |
| Header-based routing | Limited | Yes |
| Multi-cluster | No | Yes (with GKE Enterprise) |
| Role separation | No | Yes (infra vs app teams) |
| Standard | Kubernetes v1 | gateway.networking.k8s.io/v1 |
| GKE integration | GCE Ingress Controller | Native GKE Gateway Controller |

---

## Managed Prometheus and Monitoring

### GKE Managed Prometheus

Google Cloud Managed Service for Prometheus (GMP) is a fully managed, multi-cloud
Prometheus-compatible monitoring service:

```hcl
resource "google_container_cluster" "primary" {
  name     = "primary"
  location = var.region

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]

    managed_prometheus {
      enabled = true
    }
  }
}
```

### Deploying PodMonitoring Resources

With GMP enabled, you use `PodMonitoring` CRDs instead of `ServiceMonitor`:

```hcl
resource "kubernetes_manifest" "app_pod_monitoring" {
  manifest = {
    apiVersion = "monitoring.googleapis.com/v1"
    kind       = "PodMonitoring"
    metadata = {
      name      = "app-monitoring"
      namespace = "production"
    }
    spec = {
      selector = {
        matchLabels = {
          app = "my-app"
        }
      }
      endpoints = [{
        port     = "metrics"
        interval = "30s"
        path     = "/metrics"
      }]
    }
  }
}
```

### Cloud Monitoring Dashboard

```hcl
resource "google_monitoring_dashboard" "gke" {
  dashboard_json = jsonencode({
    displayName = "GKE Cluster - ${var.environment}"
    gridLayout = {
      columns = 2
      widgets = [
        {
          title = "CPU Utilization"
          xyChart = {
            dataSets = [{
              timeSeriesQuery = {
                prometheusQuery = "avg(rate(container_cpu_usage_seconds_total{namespace!='kube-system'}[5m])) by (namespace)"
              }
            }]
          }
        },
        {
          title = "Memory Usage"
          xyChart = {
            dataSets = [{
              timeSeriesQuery = {
                prometheusQuery = "sum(container_memory_working_set_bytes{namespace!='kube-system'}) by (namespace)"
              }
            }]
          }
        }
      ]
    }
  })
}
```

### Alerting

```hcl
resource "google_monitoring_alert_policy" "high_cpu" {
  display_name = "GKE High CPU - ${var.environment}"
  combiner     = "OR"

  conditions {
    display_name = "CPU utilization > 80%"

    condition_prometheus_query_language {
      query    = "avg(rate(container_cpu_usage_seconds_total{cluster='${var.cluster_name}'}[5m])) by (namespace) > 0.8"
      duration = "300s"

      alert_rule = "AlwaysOn"
    }
  }

  notification_channels = var.notification_channels

  alert_strategy {
    auto_close = "1800s"
  }
}
```

---

## Ingress and Load Balancing

### GKE Ingress with Google Cloud Load Balancer

```hcl
resource "kubernetes_ingress_v1" "app" {
  metadata {
    name      = "app-ingress"
    namespace = "production"

    annotations = {
      "kubernetes.io/ingress.class"                 = "gce"
      "kubernetes.io/ingress.global-static-ip-name" = google_compute_global_address.app.name
      "networking.gke.io/managed-certificates"      = "app-cert"
      "kubernetes.io/ingress.allow-http"             = "false"
    }
  }

  spec {
    rule {
      host = "app.${var.domain_name}"
      http {
        path {
          path      = "/*"
          path_type = "ImplementationSpecific"
          backend {
            service {
              name = "app-service"
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }
}

# Reserve a static IP for the load balancer
resource "google_compute_global_address" "app" {
  name = "app-lb-ip"
}

# GKE Managed Certificate
resource "kubernetes_manifest" "managed_cert" {
  manifest = {
    apiVersion = "networking.gke.io/v1"
    kind       = "ManagedCertificate"
    metadata = {
      name      = "app-cert"
      namespace = "production"
    }
    spec = {
      domains = ["app.${var.domain_name}"]
    }
  }
}
```

---

## Common Patterns and Best Practices

### Pattern 1: Addon Module

Create a reusable module for each Helm chart addon:

```hcl
# modules/addons/ingress-nginx/main.tf

data "google_client_config" "default" {}

provider "helm" {
  kubernetes {
    host                   = "https://${var.cluster_endpoint}"
    token                  = data.google_client_config.default.access_token
    cluster_ca_certificate = base64decode(var.cluster_ca_certificate)
  }
}

resource "helm_release" "ingress_nginx" {
  name       = "ingress-nginx"
  repository = "https://kubernetes.github.io/ingress-nginx"
  chart      = "ingress-nginx"
  version    = var.chart_version
  namespace  = "ingress-nginx"

  create_namespace = true
  values           = [var.values_yaml]
  timeout          = var.timeout
  wait             = true
}
```

### Pattern 2: Dependency Chain

Ensure addons are deployed in the correct order:

```hcl
# 1. Cluster and node pools first
module "gke" { ... }

# 2. Core cluster services
module "cert_manager" {
  depends_on = [module.gke]
}

# 3. Ingress (needs cert-manager for TLS)
module "ingress_nginx" {
  depends_on = [module.cert_manager]
}

# 4. DNS (needs ingress for LoadBalancer IP)
module "external_dns" {
  depends_on = [module.ingress_nginx]
}

# 5. Monitoring (needs everything else to be running)
module "prometheus" {
  depends_on = [module.ingress_nginx]
}
```

### Pattern 3: Conditional Addons

```hcl
module "prometheus" {
  count  = var.enable_monitoring ? 1 : 0
  source = "../../modules/addons/prometheus"
  # ...
}

module "grafana" {
  count  = var.enable_monitoring ? 1 : 0
  source = "../../modules/addons/grafana"
  # ...
  depends_on = [module.prometheus]
}
```

### Best Practice: Avoid Provider Blocks in Child Modules

The Terraform documentation recommends configuring providers only in root modules.
However, the Helm and Kubernetes providers often need cluster-specific configuration.
The pragmatic approach is to pass the cluster credentials as variables:

```hcl
# In the root module
module "addons" {
  source = "../../modules/addons"

  cluster_endpoint       = module.gke.cluster_endpoint
  cluster_ca_certificate = module.gke.cluster_ca_certificate
  # The token comes from google_client_config in the root module
}
```

---

## Summary

| Integration | Key Concept |
|-------------|-------------|
| Kubernetes provider | Uses `google_client_config` token for authentication |
| Helm provider | Same auth pattern; deploys charts to GKE |
| Gateway API | Native GKE support; replaces Ingress |
| Managed Prometheus | GKE-native monitoring with PromQL support |
| GKE Managed Certs | Free Google-managed TLS certificates |
| Addon modules | Reusable Helm chart wrappers with dependency ordering |

Next: [06-security-scaling.md](./06-security-scaling.md) - Security, Scaling, Cost Optimization.
