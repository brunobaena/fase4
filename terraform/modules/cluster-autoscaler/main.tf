# Cluster Autoscaler: adiciona nodes ao node group quando ha pods Pending por falta de
# capacidade (CPU, memoria ou limite de pods por node do VPC CNI) e remove nodes ociosos.
# Os ASGs sao descobertos pelas tags que o EKS aplica nos managed node groups.
resource "helm_release" "cluster_autoscaler" {
  name             = "cluster-autoscaler"
  repository       = "https://kubernetes.github.io/autoscaler"
  chart            = "cluster-autoscaler"
  version          = var.chart_version != "" ? var.chart_version : null
  namespace        = var.namespace
  create_namespace = false

  atomic          = true
  cleanup_on_fail = true
  wait            = true
  timeout         = 300

  values = [yamlencode({
    cloudProvider = "aws"
    awsRegion     = var.aws_region

    autoDiscovery = {
      clusterName = var.cluster_name
    }

    # A imagem deve acompanhar a versao minor do Kubernetes do cluster.
    image = {
      tag = var.image_tag
    }

    rbac = {
      serviceAccount = {
        create = true
        name   = var.service_account_name
        annotations = {
          "eks.amazonaws.com/role-arn" = var.role_arn
        }
      }
    }

    extraArgs = {
      "balance-similar-node-groups"   = true
      "skip-nodes-with-system-pods"   = false
      "skip-nodes-with-local-storage" = false
      "expander"                      = "least-waste"
      "scale-down-unneeded-time"      = "5m"
      "scale-down-delay-after-add"    = "5m"
    }

    resources = {
      requests = {
        cpu    = "50m"
        memory = "128Mi"
      }
      limits = {
        cpu    = "200m"
        memory = "256Mi"
      }
    }
  })]
}
