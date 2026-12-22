variable "namespace" {
  description = "Namespace de instalacao do OTel Collector"
  type        = string
  default     = "observability"
}

variable "chart_version" {
  description = "Versao do chart Helm opentelemetry-collector (vazio = mais recente)"
  type        = string
  default     = "0.185.0"
}

variable "cluster_name" {
  description = "Nome do cluster carimbado nos recursos de telemetria"
  type        = string
}

variable "newrelic_otlp_endpoint" {
  description = "Endpoint OTLP do New Relic conforme a regiao (US ou EU)"
  type        = string
  default     = "https://otlp.nr-data.net:4318"
}

variable "license_secret_name" {
  description = "Secret do Kubernetes com a license key do New Relic"
  type        = string
  default     = "newrelic-license-key"
}

variable "license_secret_key" {
  description = "Chave dentro do Secret que guarda a license key"
  type        = string
  default     = "licenseKey"
}
