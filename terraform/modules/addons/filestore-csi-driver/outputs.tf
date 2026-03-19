output "storage_class_names" {
  description = "Names of created Filestore storage classes"
  value = compact([
    kubernetes_storage_class_v1.filestore_standard.metadata[0].name,
    var.create_premium_class ? kubernetes_storage_class_v1.filestore_premium[0].metadata[0].name : "",
    var.create_enterprise_class ? kubernetes_storage_class_v1.filestore_enterprise[0].metadata[0].name : "",
  ])
}

output "snapshot_class_name" {
  description = "Name of the Filestore VolumeSnapshotClass"
  value       = var.create_snapshot_class ? "filestore-snapclass" : null
}
