output "namespace" {
  value = helm_release.newrelic.namespace
}

output "license_key_secret_name" {
  description = "Nome do secret no Secrets Manager com a license key (vazio se nao configurada)"
  value       = var.license_key != "" ? aws_secretsmanager_secret.license_key[0].name : ""
  sensitive   = true
}

output "license_key_command" {
  description = "Le a license key do New Relic no Secrets Manager"
  value       = "aws secretsmanager get-secret-value --secret-id ${var.project_name}/newrelic-license-key --region ${var.aws_region} --query SecretString --output text"
}

output "user_api_key_command" {
  description = "Le a User API key (NRAK-) do New Relic no Secrets Manager"
  value       = "aws secretsmanager get-secret-value --secret-id ${var.project_name}/newrelic-user-api-key --region ${var.aws_region} --query SecretString --output text"
}
