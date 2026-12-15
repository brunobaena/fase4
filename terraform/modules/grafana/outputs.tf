output "namespace" {
  value = helm_release.grafana.namespace
}

output "port_forward_command" {
  description = "Execute e acesse http://localhost:3000"
  value       = "kubectl -n ${helm_release.grafana.namespace} port-forward svc/grafana 3000:80"
}

output "admin_password_command" {
  description = "Le a senha do usuario admin no Secrets Manager"
  value       = "aws secretsmanager get-secret-value --secret-id ${aws_secretsmanager_secret.admin_password.name} --region ${var.aws_region} --query SecretString --output text"
}

output "ingress_hostname_command" {
  description = "Hostname do NLB compartilhado por onde o Grafana e acessado"
  value       = "kubectl -n ingress-nginx get svc ingress-nginx-controller -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'"
}

output "url" {
  description = "URL HTTP do Grafana pelo ingress-nginx (restrita aos CIDRs de allowed_cidrs)"
  value       = "http://${data.kubernetes_service_v1.ingress_controller.status[0].load_balancer[0].ingress[0].hostname}"
}

output "allowed_cidrs" {
  description = "CIDRs efetivamente aplicados na anotacao whitelist-source-range"
  value       = var.allowed_cidrs
}
