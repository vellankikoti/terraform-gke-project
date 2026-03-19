###############################################################################
# GCE Persistent Disk CSI Driver - Storage Classes
# The pd-csi-driver is built into GKE. This module creates StorageClass
# resources for pd-standard, pd-ssd, and pd-balanced disk types.
###############################################################################

resource "kubernetes_storage_class_v1" "pd_standard" {
  metadata {
    name = "pd-standard"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = tostring(var.default_storage_class == "pd-standard")
    }
    labels = var.labels
  }

  storage_provisioner    = "pd.csi.storage.gke.io"
  reclaim_policy         = var.reclaim_policy
  volume_binding_mode    = var.volume_binding_mode
  allow_volume_expansion = var.allow_volume_expansion

  parameters = {
    type                        = "pd-standard"
    "csi.storage.k8s.io/fstype" = var.fs_type
  }

  allowed_topologies {
    match_label_expressions {
      key    = "topology.gke.io/zone"
      values = var.allowed_zones
    }
  }
}

resource "kubernetes_storage_class_v1" "pd_ssd" {
  metadata {
    name = "pd-ssd"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = tostring(var.default_storage_class == "pd-ssd")
    }
    labels = var.labels
  }

  storage_provisioner    = "pd.csi.storage.gke.io"
  reclaim_policy         = var.reclaim_policy
  volume_binding_mode    = var.volume_binding_mode
  allow_volume_expansion = var.allow_volume_expansion

  parameters = {
    type                        = "pd-ssd"
    "csi.storage.k8s.io/fstype" = var.fs_type
  }

  allowed_topologies {
    match_label_expressions {
      key    = "topology.gke.io/zone"
      values = var.allowed_zones
    }
  }
}

resource "kubernetes_storage_class_v1" "pd_balanced" {
  metadata {
    name = "pd-balanced"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = tostring(var.default_storage_class == "pd-balanced")
    }
    labels = var.labels
  }

  storage_provisioner    = "pd.csi.storage.gke.io"
  reclaim_policy         = var.reclaim_policy
  volume_binding_mode    = var.volume_binding_mode
  allow_volume_expansion = var.allow_volume_expansion

  parameters = {
    type                        = "pd-balanced"
    "csi.storage.k8s.io/fstype" = var.fs_type
  }

  allowed_topologies {
    match_label_expressions {
      key    = "topology.gke.io/zone"
      values = var.allowed_zones
    }
  }
}

# Regional PD storage class for HA workloads
resource "kubernetes_storage_class_v1" "pd_ssd_regional" {
  count = var.create_regional_storage_class ? 1 : 0

  metadata {
    name   = "pd-ssd-regional"
    labels = var.labels
  }

  storage_provisioner    = "pd.csi.storage.gke.io"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type                        = "pd-ssd"
    "replication-type"          = "regional-pd"
    "csi.storage.k8s.io/fstype" = var.fs_type
  }
}

# VolumeSnapshotClass for PD CSI
resource "kubernetes_manifest" "volume_snapshot_class" {
  count = var.create_snapshot_class ? 1 : 0

  manifest = {
    apiVersion = "snapshot.storage.k8s.io/v1"
    kind       = "VolumeSnapshotClass"
    metadata = {
      name = "pd-csi-snapclass"
    }
    driver         = "pd.csi.storage.gke.io"
    deletionPolicy = var.snapshot_deletion_policy
  }
}
