###############################################################################
# GCP Config Connector
# Manages GCP resources as Kubernetes objects using Config Connector
# Config Connector is installed as a GKE add-on; this module configures it
###############################################################################

# ConfigConnectorContext for namespace-scoped management
resource "kubernetes_manifest" "config_connector_context" {
  for_each = { for ctx in var.connector_contexts : ctx.namespace => ctx }

  manifest = {
    apiVersion = "core.cnrm.cloud.google.com/v1beta1"
    kind       = "ConfigConnectorContext"
    metadata = {
      name      = "configconnectorcontext.core.cnrm.cloud.google.com"
      namespace = each.value.namespace
    }
    spec = {
      googleServiceAccount = each.value.google_service_account
      requestTimeout       = each.value.request_timeout
      stateIntoSpec        = each.value.state_into_spec
    }
  }

  depends_on = [kubernetes_namespace_v1.config_connector_namespaces]
}

# Create namespaces for Config Connector contexts
resource "kubernetes_namespace_v1" "config_connector_namespaces" {
  for_each = { for ctx in var.connector_contexts : ctx.namespace => ctx if ctx.create_namespace }

  metadata {
    name = each.value.namespace
    annotations = {
      "cnrm.cloud.google.com/project-id" = each.value.project_id != "" ? each.value.project_id : var.project_id
    }
    labels = merge(var.labels, {
      "managed-by" = "terraform"
    })
  }
}

# Kubernetes Service Account annotated for Workload Identity
resource "kubernetes_service_account_v1" "config_connector_sa" {
  for_each = { for ctx in var.connector_contexts : ctx.namespace => ctx }

  metadata {
    name      = "cnrm-controller-manager-${each.value.namespace}"
    namespace = "cnrm-system"
    annotations = {
      "iam.gke.io/gcp-service-account" = each.value.google_service_account
    }
  }
}

# Workload Identity binding for each context
resource "google_service_account_iam_member" "workload_identity" {
  for_each = { for ctx in var.connector_contexts : ctx.namespace => ctx if ctx.create_workload_identity_binding }

  service_account_id = "projects/${var.project_id}/serviceAccounts/${each.value.google_service_account}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[cnrm-system/cnrm-controller-manager-${each.value.namespace}]"
}

# Cluster-scoped Config Connector mode (optional)
resource "kubernetes_manifest" "config_connector" {
  count = var.configure_cluster_mode ? 1 : 0

  manifest = {
    apiVersion = "core.cnrm.cloud.google.com/v1beta1"
    kind       = "ConfigConnector"
    metadata = {
      name = "configconnector.core.cnrm.cloud.google.com"
    }
    spec = {
      mode                   = var.cluster_mode
      googleServiceAccount   = var.cluster_mode == "cluster" ? var.cluster_google_service_account : null
      stateIntoSpec          = var.cluster_state_into_spec
    }
  }
}

# Default namespace annotations for project binding
resource "kubernetes_namespace_v1" "default_project_namespace" {
  count = var.create_default_project_namespace ? 1 : 0

  metadata {
    name = var.default_project_namespace
    annotations = {
      "cnrm.cloud.google.com/project-id" = var.project_id
    }
    labels = merge(var.labels, {
      "purpose"    = "config-connector"
      "managed-by" = "terraform"
    })
  }
}
