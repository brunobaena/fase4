output "namespace" {
  value = helm_release.otel_collector.namespace
}

output "otlp_grpc_endpoint" {
  description = "Endpoint OTLP gRPC para os microsservicos (OTEL_EXPORTER_OTLP_ENDPOINT)"
  value       = "http://otel-collector-opentelemetry-collector.${helm_release.otel_collector.namespace}.svc.cluster.local:4317"
}

output "otlp_http_endpoint" {
  description = "Endpoint OTLP HTTP para os microsservicos"
  value       = "http://otel-collector-opentelemetry-collector.${helm_release.otel_collector.namespace}.svc.cluster.local:4318"
}

output "port_forward_command" {
  description = "Execute e envie OTLP HTTP para http://localhost:4318"
  value       = "kubectl -n ${helm_release.otel_collector.namespace} port-forward svc/otel-collector-opentelemetry-collector 4317:4317 4318:4318"
}
