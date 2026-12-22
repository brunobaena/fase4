variable "namespace" {
  description = "Namespace de instalacao do Prometheus"
  type        = string
  default     = "observability"
}

variable "chart_version" {
  description = "Versao do chart Helm kube-prometheus-stack (vazio = mais recente)"
  type        = string
  default     = "96.9.1"
}

variable "retention" {
  description = "Retencao do TSDB do Prometheus (tempo)"
  type        = string
  default     = "6h"
}

variable "retention_size" {
  description = "Retencao do TSDB do Prometheus (tamanho)"
  type        = string
  default     = "2GiB"
}
