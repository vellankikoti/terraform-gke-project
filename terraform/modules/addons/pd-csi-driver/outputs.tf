output "storage_class_names" {
  description = "Names of created storage classes"
  value = compact([
    kubernetes_storage_class_v1.pd_standard.metadata[0].name,
    kubernetes_storage_class_v1.pd_ssd.metadata[0].name,
    kubernetes_storage_class_v1.pd_balanced.metadata[0].name,
    var.create_regional_storage_class ? kubernetes_storage_class_v1.pd_ssd_regional[0].metadata[0].name : "",
  ])
}

output "default_storage_class" {
  description = "Name of the default storage class"
  value       = var.default_storage_class
}

output "snapshot_class_name" {
  description = "Name of the VolumeSnapshotClass"
  value       = var.create_snapshot_class ? "pd-csi-snapclass" : null
}
