output "namespace" {
  value = helm_release.prometheus.namespace
}

output "service_url" {
  description = "URL interna do Prometheus usada como datasource no Grafana"
  value       = "http://prometheus-operated.${helm_release.prometheus.namespace}.svc.cluster.local:9090"
}

output "port_forward_command" {
  description = "Execute e acesse http://localhost:9090"
  value       = "kubectl -n ${helm_release.prometheus.namespace} port-forward svc/kube-prometheus-stack-prometheus 9090:9090"
}
