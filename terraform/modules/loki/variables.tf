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

variable "promtail_chart_version" {
  description = "Versao do chart Helm promtail (vazio = mais recente)"
  type        = string
  default     = "6.17.1"
}

variable "retention_period" {
  description = "Retencao dos logs no Loki"
  type        = string
  default     = "24h"
}
