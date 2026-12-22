# Controller exigido pelos Ingress em k8s/ (ingressClassName: nginx e anotacoes nginx.ingress.kubernetes.io/*).
# Atencao: o projeto ingress-nginx foi aposentado em marco/2026 (sem novas correcoes de seguranca).
resource "helm_release" "ingress_nginx" {
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  version          = var.chart_version != "" ? var.chart_version : null
  namespace        = var.namespace
  create_namespace = true

  atomic          = true
  cleanup_on_fail = true
  wait            = true
  timeout         = 600

  values = [yamlencode({
    controller = {
      # Duas replicas em AZs diferentes: com externalTrafficPolicy = Local cada node que roda
      # o controller passa no health check do NLB. Com uma replica, o node escolhido e o unico
      # alvo saudavel e uma remocao do pod deixa o NLB sem alvo.
      replicaCount = 2

      topologySpreadConstraints = [
        {
          maxSkew           = 1
          topologyKey       = "topology.kubernetes.io/zone"
          whenUnsatisfiable = "ScheduleAnyway"
          labelSelector = {
            matchLabels = {
              "app.kubernetes.io/name"      = "ingress-nginx"
              "app.kubernetes.io/instance"  = "ingress-nginx"
              "app.kubernetes.io/component" = "controller"
            }
          }
          # Ignora pods de revisoes antigas no calculo do skew durante o rolling update.
          matchLabelKeys = ["pod-template-hash"]
        },
      ]

      service = {
        type = "LoadBalancer"
        # Com o padrao "Cluster" o kube-proxy faz SNAT e o nginx enxerga o IP do node, nao o
        # do cliente. Isso quebra as anotacoes whitelist-source-range (Ingress do Grafana e do
        # ArgoCD respondiam 403). "Local" preserva o IP de origem.
        externalTrafficPolicy = "Local"
        annotations = {
          "service.beta.kubernetes.io/aws-load-balancer-type"                              = "nlb"
          "service.beta.kubernetes.io/aws-load-balancer-cross-zone-load-balancing-enabled" = "true"
        }
      }
      resources = {
        requests = {
          cpu    = "100m"
          memory = "128Mi"
        }
        limits = {
          cpu    = "500m"
          memory = "256Mi"
        }
      }
    }
  })]
}
