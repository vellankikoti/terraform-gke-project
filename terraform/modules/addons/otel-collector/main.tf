###############################################################################
# OpenTelemetry Collector - Helm Release
# Collects traces, metrics, and logs; exports to Cloud Trace & Cloud Monitoring
###############################################################################

resource "helm_release" "otel_collector" {
  name             = "otel-collector"
  repository       = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart            = "opentelemetry-collector"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # Deployment mode
  set {
    name  = "mode"
    value = var.mode
  }

  # Replicas (for deployment mode)
  dynamic "set" {
    for_each = var.mode == "deployment" ? [var.replica_count] : []
    content {
      name  = "replicaCount"
      value = set.value
    }
  }

  # Service account with Workload Identity
  set {
    name  = "serviceAccount.annotations.iam\\.gke\\.io/gcp-service-account"
    value = var.gcp_service_account_email
  }

  # Ports
  set {
    name  = "ports.otlp.enabled"
    value = "true"
  }

  set {
    name  = "ports.otlp-http.enabled"
    value = "true"
  }

  set {
    name  = "ports.prometheus.enabled"
    value = tostring(var.enable_metrics)
  }

  # Resources
  set {
    name  = "resources.requests.cpu"
    value = var.resources.requests_cpu
  }

  set {
    name  = "resources.requests.memory"
    value = var.resources.requests_memory
  }

  set {
    name  = "resources.limits.cpu"
    value = var.resources.limits_cpu
  }

  set {
    name  = "resources.limits.memory"
    value = var.resources.limits_memory
  }

  # Collector configuration via values
  values = [yamlencode({
    config = {
      receivers = {
        otlp = {
          protocols = {
            grpc = {
              endpoint = "0.0.0.0:4317"
            }
            http = {
              endpoint = "0.0.0.0:4318"
            }
          }
        }
        prometheus = var.enable_self_metrics ? {
          config = {
            scrape_configs = [
              {
                job_name        = "otel-collector"
                scrape_interval = "30s"
                static_configs = [
                  {
                    targets = ["0.0.0.0:8888"]
                  }
                ]
              }
            ]
          }
        } : null
      }

      processors = {
        batch = {
          timeout          = "5s"
          send_batch_size  = 1024
        }
        memory_limiter = {
          check_interval         = "1s"
          limit_percentage       = 80
          spike_limit_percentage = 25
        }
        resourcedetection = {
          detectors = ["env", "gcp"]
          timeout   = "5s"
          override  = false
        }
        k8sattributes = {
          auth_type   = "serviceAccount"
          passthrough = false
          extract = {
            metadata = [
              "k8s.pod.name",
              "k8s.pod.uid",
              "k8s.deployment.name",
              "k8s.namespace.name",
              "k8s.node.name",
            ]
          }
        }
      }

      exporters = {
        googlecloud = {
          project = var.project_id
          trace = {
            attribute_mappings = var.trace_attribute_mappings
          }
          metric = {
            prefix = var.metric_prefix
          }
          log = {}
        }
        debug = {
          verbosity = var.debug_verbosity
        }
      }

      extensions = {
        health_check = {
          endpoint = "0.0.0.0:13133"
        }
      }

      service = {
        extensions = ["health_check"]
        pipelines = {
          traces = {
            receivers  = ["otlp"]
            processors = ["memory_limiter", "resourcedetection", "k8sattributes", "batch"]
            exporters  = ["googlecloud"]
          }
          metrics = {
            receivers  = ["otlp"]
            processors = ["memory_limiter", "resourcedetection", "k8sattributes", "batch"]
            exporters  = ["googlecloud"]
          }
          logs = {
            receivers  = ["otlp"]
            processors = ["memory_limiter", "resourcedetection", "k8sattributes", "batch"]
            exporters  = ["googlecloud"]
          }
        }
        telemetry = {
          metrics = {
            address = "0.0.0.0:8888"
          }
        }
      }
    }
  })]
}

# Workload Identity binding
resource "google_service_account_iam_member" "workload_identity" {
  count = var.create_workload_identity_binding ? 1 : 0

  service_account_id = "projects/${var.project_id}/serviceAccounts/${var.gcp_service_account_email}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${var.namespace}/otel-collector-opentelemetry-collector]"
}
