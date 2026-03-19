###############################################################################
# Fluent Bit - Helm Release for Log Aggregation to Cloud Logging
# Lightweight log processor and forwarder
###############################################################################

resource "helm_release" "fluent_bit" {
  name             = "fluent-bit"
  repository       = "https://fluent.github.io/helm-charts"
  chart            = "fluent-bit"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true
  timeout          = var.timeout
  atomic           = true
  cleanup_on_fail  = true

  # DaemonSet config
  set {
    name  = "kind"
    value = "DaemonSet"
  }

  # Service account with Workload Identity
  set {
    name  = "serviceAccount.create"
    value = "true"
  }

  set {
    name  = "serviceAccount.annotations.iam\\.gke\\.io/gcp-service-account"
    value = var.gcp_service_account_email
  }

  # Tolerations to run on all nodes
  set {
    name  = "tolerations[0].operator"
    value = "Exists"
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

  # Prometheus metrics
  set {
    name  = "serviceMonitor.enabled"
    value = tostring(var.enable_metrics)
  }

  # Fluent Bit configuration
  values = [yamlencode({
    config = {
      service = <<-EOT
        [SERVICE]
            Daemon        Off
            Flush         ${var.flush_interval}
            Log_Level     ${var.log_level}
            Parsers_File  /fluent-bit/etc/parsers.conf
            HTTP_Server   On
            HTTP_Listen   0.0.0.0
            HTTP_Port     2020
            Health_Check  On
      EOT

      inputs = <<-EOT
        [INPUT]
            Name              tail
            Tag               kube.*
            Path              /var/log/containers/*.log
            Parser            cri
            DB                /var/log/flb_kube.db
            Mem_Buf_Limit     ${var.mem_buf_limit}
            Skip_Long_Lines   On
            Refresh_Interval  10
            Read_from_Head    ${var.read_from_head ? "On" : "Off"}

        [INPUT]
            Name              systemd
            Tag               host.*
            Systemd_Filter    _SYSTEMD_UNIT=kubelet.service
            Read_From_Tail    On
      EOT

      filters = <<-EOT
        [FILTER]
            Name                kubernetes
            Match               kube.*
            Kube_URL            https://kubernetes.default.svc:443
            Kube_CA_File        /var/run/secrets/kubernetes.io/serviceaccount/ca.crt
            Kube_Token_File     /var/run/secrets/kubernetes.io/serviceaccount/token
            Kube_Tag_Prefix     kube.var.log.containers.
            Merge_Log           On
            Merge_Log_Key       log_processed
            Keep_Log            Off
            K8S-Logging.Parser  On
            K8S-Logging.Exclude On
            Labels              On
            Annotations         Off
            Buffer_Size         32k

        [FILTER]
            Name    grep
            Match   kube.*
            Exclude log ^$

        [FILTER]
            Name   modify
            Match  *
            Add    cluster_name ${var.cluster_name}
      EOT

      outputs = <<-EOT
        [OUTPUT]
            Name                       stackdriver
            Match                      kube.*
            Resource                   k8s_container
            k8s_cluster_name           ${var.cluster_name}
            k8s_cluster_location       ${var.cluster_location}
            severity_key               severity
            tag_prefix                 kube.var.log.containers.
            Workers                    ${var.output_workers}

        [OUTPUT]
            Name                       stackdriver
            Match                      host.*
            Resource                   k8s_node
            k8s_cluster_name           ${var.cluster_name}
            k8s_cluster_location       ${var.cluster_location}
      EOT

      customParsers = <<-EOT
        [PARSER]
            Name        cri
            Format      regex
            Regex       ^(?<time>[^ ]+) (?<stream>stdout|stderr) (?<logtag>[^ ]*) (?<log>.*)$
            Time_Key    time
            Time_Format %Y-%m-%dT%H:%M:%S.%L%z

        [PARSER]
            Name        json
            Format      json
            Time_Key    time
            Time_Format %d/%b/%Y:%H:%M:%S %z
      EOT
    }

    volumeMounts = [
      {
        name      = "varlog"
        mountPath = "/var/log"
      },
      {
        name      = "varlibdockercontainers"
        mountPath = "/var/lib/docker/containers"
        readOnly  = true
      }
    ]

    volumes = [
      {
        name = "varlog"
        hostPath = {
          path = "/var/log"
        }
      },
      {
        name = "varlibdockercontainers"
        hostPath = {
          path = "/var/lib/docker/containers"
        }
      }
    ]
  })]
}

# Workload Identity binding
resource "google_service_account_iam_member" "workload_identity" {
  count = var.create_workload_identity_binding ? 1 : 0

  service_account_id = "projects/${var.project_id}/serviceAccounts/${var.gcp_service_account_email}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${var.namespace}/fluent-bit]"
}
