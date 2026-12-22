variable "namespace" {
  description = "Namespace de instalacao do Cluster Autoscaler (deve bater com o IRSA)"
  type        = string
  default     = "kube-system"
}

variable "chart_version" {
  description = "Versao do chart Helm cluster-autoscaler (vazio = mais recente)"
  type        = string
  default     = "9.61.0"
}

variable "image_tag" {
  description = "Tag da imagem do Cluster Autoscaler, alinhada a versao minor do EKS"
  type        = string
  default     = "v1.36.2"
}

variable "service_account_name" {
  description = "Nome do ServiceAccount do Cluster Autoscaler (deve bater com o IRSA)"
  type        = string
  default     = "cluster-autoscaler"
}

variable "cluster_name" {
  description = "Nome do cluster EKS usado no auto-discovery dos ASGs"
  type        = string
}

variable "aws_region" {
  description = "Regiao AWS do cluster"
  type        = string
}

variable "role_arn" {
  description = "ARN da IAM Role IRSA anotada no ServiceAccount do Cluster Autoscaler"
  type        = string
}
