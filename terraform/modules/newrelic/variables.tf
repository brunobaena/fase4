variable "namespace" {
  description = "Namespace de instalacao do nr-k8s-otel-collector"
  type        = string
  default     = "newrelic"
}

variable "chart_version" {
  description = "Versao do chart Helm nr-k8s-otel-collector (vazio = mais recente)"
  type        = string
  default     = ""
}

variable "project_name" {
  description = "Nome do projeto usado como prefixo do secret no Secrets Manager"
  type        = string
}

variable "cluster_name" {
  description = "Nome do cluster exibido no New Relic (parametro cluster do chart)"
  type        = string
}

variable "license_key" {
  description = "License key do New Relic. Vazio desabilita o secret no Secrets Manager"
  type        = string
  sensitive   = true
  default     = ""
}

variable "user_api_key" {
  description = "User API key (NRAK-) do New Relic usada pelo Grafana. Vazio desabilita o secret"
  type        = string
  sensitive   = true
  default     = ""
}

variable "aws_region" {
  description = "Regiao AWS (usada no comando de leitura da license key)"
  type        = string
  default     = "us-east-2"
}

variable "low_data_mode" {
  description = "Reduz o volume de dados enviados ao New Relic"
  type        = bool
  default     = true
}

variable "enable_atp" {
  description = "Habilita o ATP (Advanced Telemetry Processing) do New Relic"
  type        = bool
  default     = false
}

variable "otel_application_containers" {
  description = "Containers cujos logs sao encaminhados ao Loki pelo OTel Collector"
  type        = list(string)
  default     = []
}
