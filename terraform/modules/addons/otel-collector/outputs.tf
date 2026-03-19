output "namespace" {
  description = "Namespace where OpenTelemetry Collector is deployed"
  value       = helm_release.otel_collector.namespace
}

output "release_name" {
  description = "Helm release name"
  value       = helm_release.otel_collector.name
}

output "release_status" {
  description = "Status of the Helm release"
  value       = helm_release.otel_collector.status
}

output "otlp_grpc_endpoint" {
  description = "OTLP gRPC endpoint for sending telemetry"
  value       = "otel-collector-opentelemetry-collector.${var.namespace}.svc.cluster.local:4317"
}

output "otlp_http_endpoint" {
  description = "OTLP HTTP endpoint for sending telemetry"
  value       = "otel-collector-opentelemetry-collector.${var.namespace}.svc.cluster.local:4318"
}
