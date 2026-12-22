variable "namespace" {
  description = "Namespace de instalacao do Grafana"
  type        = string
  default     = "observability"
}

variable "chart_version" {
  description = "Versao do chart Helm grafana (vazio = mais recente)"
  type        = string
  default     = "15.5.1"
}

variable "admin_user" {
  description = "Usuario administrador do Grafana"
  type        = string
  default     = "admin"
}

variable "project_name" {
  description = "Nome do projeto usado como prefixo do secret no Secrets Manager"
  type        = string
}

variable "aws_region" {
  description = "Regiao AWS (usada no comando de leitura da senha)"
  type        = string
  default     = "us-east-2"
}

variable "allowed_cidrs" {
  description = "CIDRs autorizados a acessar o Grafana pelo ingress-nginx (mesmo valor de argocd_allowed_cidrs)"
  type        = list(string)

  validation {
    condition     = length(var.allowed_cidrs) > 0
    error_message = "Informe ao menos um CIDR em allowed_cidrs para nao expor o Grafana a internet."
  }
}

variable "ingress_class_name" {
  description = "IngressClass usada pelo controller do ingress-nginx"
  type        = string
  default     = "nginx"
}

variable "newrelic_graphql_url" {
  description = "Endpoint NerdGraph do New Relic conforme a regiao"
  type        = string
  default     = "https://api.newrelic.com/graphql"
}

variable "newrelic_user_key_secret_name" {
  description = "Secret do Kubernetes com a User API key (NRAK-) usada para consultar o New Relic"
  type        = string
  default     = "newrelic-user-api-key"
}

variable "newrelic_user_key_secret_key" {
  description = "Chave dentro do Secret que guarda a User API key"
  type        = string
  default     = "userApiKey"
}
