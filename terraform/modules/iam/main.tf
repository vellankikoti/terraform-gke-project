# =============================================================================
# GCP IAM Module
# =============================================================================
# Service accounts, IAM bindings, and Workload Identity configuration
# for GKE cluster access and pod identity.
# =============================================================================

# -----------------------------------------------------------------------------
# IAM Bindings for Cluster Access
# -----------------------------------------------------------------------------

# Admin access to the GKE cluster
resource "google_project_iam_member" "cluster_admin" {
  for_each = toset(var.cluster_admin_members)
  project  = var.project_id
  role     = "roles/container.admin"
  member   = each.value
}

# Developer access
resource "google_project_iam_member" "cluster_developer" {
  for_each = toset(var.cluster_developer_members)
  project  = var.project_id
  role     = "roles/container.developer"
  member   = each.value
}

# Viewer access
resource "google_project_iam_member" "cluster_viewer" {
  for_each = toset(var.cluster_viewer_members)
  project  = var.project_id
  role     = "roles/container.viewer"
  member   = each.value
}

# -----------------------------------------------------------------------------
# Workload Identity Service Accounts
# -----------------------------------------------------------------------------

resource "google_service_account" "workload" {
  for_each     = var.workload_identities
  account_id   = "sa-${var.cluster_name}-${each.key}"
  display_name = "Workload Identity SA for ${each.key} in ${var.cluster_name}"
  project      = var.project_id
}

# IAM roles for workload service accounts
resource "google_project_iam_member" "workload_roles" {
  for_each = { for pair in flatten([
    for sa_key, sa_val in var.workload_identities : [
      for role in sa_val.roles : {
        key  = "${sa_key}-${role}"
        sa   = sa_key
        role = role
      }
    ]
  ]) : pair.key => pair }

  project = var.project_id
  role    = each.value.role
  member  = "serviceAccount:${google_service_account.workload[each.value.sa].email}"
}

# Workload Identity binding: allow K8s SA to impersonate GCP SA
resource "google_service_account_iam_member" "workload_identity" {
  for_each           = var.workload_identities
  service_account_id = google_service_account.workload[each.key].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${each.value.namespace}/${each.value.service_account_name}]"
}

# -----------------------------------------------------------------------------
# CI/CD Service Account (for Workload Identity Federation)
# -----------------------------------------------------------------------------

resource "google_service_account" "cicd" {
  count        = var.create_cicd_sa ? 1 : 0
  account_id   = "sa-${var.cluster_name}-cicd"
  display_name = "CI/CD Service Account for ${var.cluster_name}"
  project      = var.project_id
}

resource "google_project_iam_member" "cicd_roles" {
  for_each = var.create_cicd_sa ? toset([
    "roles/container.developer",
    "roles/storage.objectViewer",
    "roles/artifactregistry.writer",
  ]) : toset([])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.cicd[0].email}"
}
