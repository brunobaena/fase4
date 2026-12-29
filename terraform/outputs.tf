output "argocd_namespace" {
  value = module.argocd.namespace
}

output "argocd_url" {
  description = "URL HTTPS do ArgoCD pelo seu load balancer"
  value       = module.argocd.url
}

output "ingress_hostname" {
  description = "Hostname publico do load balancer compartilhado pelas APIs"
  value       = module.ingress_nginx.hostname
}

output "service_urls" {
  description = "URLs HTTP dos servicos pelo load balancer do ingress-nginx"
  value = {
    auth_service       = "${module.ingress_nginx.url}/auth"
    flags_service      = "${module.ingress_nginx.url}/flags"
    targeting_service  = "${module.ingress_nginx.url}/targeting"
    evaluation_service = "${module.ingress_nginx.url}/evaluation"
    analytics_service  = "${module.ingress_nginx.url}/analytics"
  }
}

output "argocd_port_forward_command" {
  value = module.argocd.port_forward_command
}

output "argocd_admin_password_command" {
  value = module.argocd.admin_password_command
}

output "eks_update_kubeconfig_command" {
  value = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "vpc_id" {
  value = module.networking.vpc_id
}

output "public_subnet_ids" {
  value = module.networking.public_subnet_ids
}

output "private_subnet_ids" {
  value = module.networking.private_subnet_ids
}

output "eks_cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "eks_cluster_name" {
  value = module.eks.cluster_name
}

output "eks_oidc_provider_arn" {
  value = module.eks.oidc_provider_arn
}

output "eso_role_arn" {
  value = module.eks.eso_role_arn
}

output "analytics_role_arn" {
  value = module.eks.analytics_role_arn
}

output "evaluation_role_arn" {
  value = module.eks.evaluation_role_arn
}

output "auth_db_endpoint" {
  value = module.databases.auth_db_endpoint
}

output "flags_db_endpoint" {
  value = module.databases.flags_db_endpoint
}

output "targeting_db_endpoint" {
  value = module.databases.targeting_db_endpoint
}

output "redis_endpoint" {
  value = module.databases.redis_endpoint
}

output "dynamodb_table_name" {
  value = module.databases.dynamodb_table_name
}

output "sqs_queue_url" {
  value = module.messaging.queue_url
}

output "ecr_repository_urls" {
  value = module.ecr.repository_urls
}

output "github_actions_role_arn" {
  description = "ARN a ser configurado no secret AWS_ROLE_TO_ASSUME do GitHub Actions"
  value       = module.github_actions_oidc.role_arn
}

output "ingress_hostname_command" {
  description = "Mostra o hostname publico (NLB) das APIs"
  value       = module.ingress_nginx.hostname_command
}

output "auth_master_key_command" {
  description = "Le a MASTER_KEY do auth-service (usada em teste-e2e.sh --master-key)"
  value       = "aws secretsmanager get-secret-value --secret-id ${module.databases.auth_master_key_secret_name} --region ${var.aws_region} --query SecretString --output text"
}

output "grafana_port_forward_command" {
  description = "Execute e acesse http://localhost:3000 (dashboard ToggleMaster - Saude do Ecossistema)"
  value       = module.grafana.port_forward_command
}

output "grafana_url" {
  description = "URL do Grafana pelo ingress-nginx (restrita aos CIDRs de argocd_allowed_cidrs)"
  value       = module.grafana.url
}

output "grafana_allowed_cidrs" {
  description = "CIDRs autorizados no Ingress do Grafana (mesmo valor de argocd_allowed_cidrs)"
  value       = module.grafana.allowed_cidrs
}

output "grafana_admin_password_command" {
  description = "Le a senha do usuario admin do Grafana no Secrets Manager"
  value       = module.grafana.admin_password_command
}

output "prometheus_port_forward_command" {
  value = module.prometheus.port_forward_command
}

output "loki_port_forward_command" {
  value = module.loki.port_forward_command
}

output "otel_collector_otlp_grpc_endpoint" {
  description = "Endpoint OTLP gRPC do Collector"
  value       = module.otel_collector.otlp_grpc_endpoint
}

output "otel_collector_otlp_http_endpoint" {
  description = "Endpoint OTLP HTTP para os microsservicos (OTEL_EXPORTER_OTLP_ENDPOINT)"
  value       = module.otel_collector.otlp_http_endpoint
}

output "otel_collector_port_forward_command" {
  value = module.otel_collector.port_forward_command
}

output "newrelic_license_key_command" {
  description = "Le a license key do New Relic no Secrets Manager"
  value       = module.newrelic.license_key_command
}
