###############################################################################
# Filestore CSI Driver - Storage Classes for GCP Filestore (NFS)
# The Filestore CSI driver is enabled at the GKE cluster level.
# This module creates StorageClass resources for Filestore tiers.
###############################################################################

resource "kubernetes_storage_class_v1" "filestore_standard" {
  metadata {
    name = "filestore-standard"
    labels = merge(var.labels, {
      "app.kubernetes.io/component" = "storage"
    })
  }

  storage_provisioner    = "filestore.csi.storage.gke.io"
  reclaim_policy         = var.reclaim_policy
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    tier    = "STANDARD"
    network = var.vpc_network
  }

  mount_options = var.mount_options
}

resource "kubernetes_storage_class_v1" "filestore_premium" {
  count = var.create_premium_class ? 1 : 0

  metadata {
    name = "filestore-premium"
    labels = merge(var.labels, {
      "app.kubernetes.io/component" = "storage"
    })
  }

  storage_provisioner    = "filestore.csi.storage.gke.io"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    tier    = "PREMIUM"
    network = var.vpc_network
  }

  mount_options = var.mount_options
}

resource "kubernetes_storage_class_v1" "filestore_enterprise" {
  count = var.create_enterprise_class ? 1 : 0

  metadata {
    name = "filestore-enterprise"
    labels = merge(var.labels, {
      "app.kubernetes.io/component" = "storage"
    })
  }

  storage_provisioner    = "filestore.csi.storage.gke.io"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "Immediate"
  allow_volume_expansion = true

  parameters = {
    tier                  = "ENTERPRISE"
    network               = var.vpc_network
    multishare            = "true"
    "max-volume-size"     = var.enterprise_max_volume_size
    "instance-storage-gb" = tostring(var.enterprise_instance_storage_gb)
  }

  mount_options = var.mount_options
}

# Backup schedule for Filestore instances
resource "kubernetes_manifest" "filestore_backup_class" {
  count = var.create_snapshot_class ? 1 : 0

  manifest = {
    apiVersion = "snapshot.storage.k8s.io/v1"
    kind       = "VolumeSnapshotClass"
    metadata = {
      name = "filestore-snapclass"
    }
    driver         = "filestore.csi.storage.gke.io"
    deletionPolicy = "Delete"
  }
}
