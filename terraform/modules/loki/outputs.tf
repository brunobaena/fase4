output "namespace" {
  value = helm_release.loki.namespace
}

output "service_url" {
  description = "URL interna do Loki usada como datasource no Grafana"
  value       = "http://loki.${helm_release.loki.namespace}.svc.cluster.local:3100"
}

output "port_forward_command" {
  description = "Execute e consulte a API do Loki em http://localhost:3100"
  value       = "kubectl -n ${helm_release.loki.namespace} port-forward svc/loki 3100:3100"
}
