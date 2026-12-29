variable "namespace" {
  description = "Namespace de instalacao do Loki e do Promtail"
  type        = string
  default     = "observability"
}

variable "chart_version" {
  description = "Versao do chart Helm loki (vazio = mais recente)"
  type        = string
  default     = "7.7.0"
}

variable "alloy_chart_version" {
  description = "Versao do chart Helm alloy (vazio = mais recente)"
  type        = string
  default     = "1.17.0"
}

variable "retention_period" {
  description = "Retencao dos logs no Loki"
  type        = string
  default     = "24h"
}

variable "otel_application_containers" {
  description = "Containers que enviam os proprios logs por OTLP"
  type        = list(string)
  default     = []
}
