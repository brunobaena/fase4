# --- Senha do admin: gerada pelo Terraform e guardada no Secrets Manager (mesmo padrao do ArgoCD) ---
resource "random_password" "admin" {
  length  = 24
  special = false
}

# recovery_window_in_days = 0 permite destruir e recriar o cluster sem conflito de nome.
resource "aws_secretsmanager_secret" "admin_password" {
  name                    = "${var.project_name}/grafana-admin-password"
  description             = "Senha do usuario admin do Grafana (gerada pelo Terraform)"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "admin_password" {
  secret_id     = aws_secretsmanager_secret.admin_password.id
  secret_string = random_password.admin.result
}

# --- Grafana ---
# Datasources Prometheus e Loki provisionadas com UID fixo ("prometheus" e "loki") para que o
# dashboard de k8s/observability as referencie sem depender do nome exibido.
# O sidecar de dashboards le ConfigMaps com label grafana_dashboard=1 em qualquer namespace.
# O chart grafana saiu de grafana.github.io/helm-charts (deprecated, sem updates desde
# 30/01/2026) e passou a ser mantido em grafana-community.
resource "helm_release" "grafana" {
  name             = "grafana"
  repository       = "https://grafana-community.github.io/helm-charts"
  chart            = "grafana"
  version          = var.chart_version != "" ? var.chart_version : null
  namespace        = var.namespace
  create_namespace = true

  atomic          = true
  cleanup_on_fail = true
  # Sem upgrade_install: com ele o provider consulta o cluster no plan para descobrir a
  # release instalada e o plan falha com "Kubernetes cluster unreachable" quando o EKS
  # ainda nao existe (mesmo apply). Para adotar uma release orfa, use terraform import.
  wait    = true
  timeout = 600

  values = [yamlencode({
    adminUser     = var.admin_user
    adminPassword = random_password.admin.result

    service = {
      type = "ClusterIP"
      port = 80
    }

    persistence = {
      enabled = false
    }

    resources = {
      requests = {
        cpu    = "50m"
        memory = "128Mi"
      }
      # Grafana 13 (chart 12.x+) recomenda ao menos 512Mi; o chart injeta GOMEMLIMIT = 90% do limit.
      limits = {
        cpu    = "300m"
        memory = "512Mi"
      }
    }

    datasources = {
      "datasources.yaml" = {
        apiVersion = 1
        datasources = [
          {
            name      = "Prometheus"
            uid       = "prometheus"
            type      = "prometheus"
            access    = "proxy"
            url       = "http://prometheus-operated.${var.namespace}.svc.cluster.local:9090"
            isDefault = true
            jsonData = {
              timeInterval = "30s"
            }
          },
          {
            name     = "Loki"
            uid      = "loki"
            type     = "loki"
            access   = "proxy"
            url      = "http://loki.${var.namespace}.svc.cluster.local:3100"
            jsonData = {}
          },
          {
            # O plugin oficial grafana-newrelic-datasource e Enterprise (exige licenca Grafana
            # Enterprise ou Cloud Pro/Advanced). Como este Grafana e OSS, o APM do New Relic e
            # consultado via Infinity (OSS) falando NerdGraph/NRQL com a User API key (NRAK-).
            name   = "New Relic"
            uid    = "newrelic"
            type   = "yesoreyeram-infinity-datasource"
            access = "proxy"
            jsonData = {
              allowedHosts    = [var.newrelic_graphql_url]
              httpHeaderName1 = "API-Key"
            }
            secureJsonData = {
              # "$${...}" faz o Terraform emitir literalmente "${NEWRELIC_USER_API_KEY}",
              # que o Grafana resolve do env var no momento do provisionamento.
              httpHeaderValue1 = "$${NEWRELIC_USER_API_KEY}"
            }
          },
        ]
      }
    }

    # Plugin Infinity instalado no startup do container (o Grafana OSS nao o traz de fabrica).
    plugins = [
      "yesoreyeram-infinity-datasource",
    ]

    # A User API key vem do Secret criado pelo ExternalSecret (k8s/observability).
    # optional=true evita CreateContainerConfigError antes do primeiro sync do ArgoCD.
    envValueFrom = {
      NEWRELIC_USER_API_KEY = {
        secretKeyRef = {
          name     = var.newrelic_user_key_secret_name
          key      = var.newrelic_user_key_secret_key
          optional = true
        }
      }
    }

    sidecar = {
      dashboards = {
        enabled         = true
        label           = "grafana_dashboard"
        searchNamespace = "ALL"
      }
    }

    "grafana.ini" = {
      analytics = {
        reporting_enabled = false
        check_for_updates = false
      }
    }
  })]
}

# Ingress no ingress-nginx compartilhado, restrito aos mesmos CIDRs do ArgoCD
# (var.argocd_allowed_cidrs em terraform/main.tf). Sem TLS: o acesso e HTTP pelo NLB.
data "kubernetes_service_v1" "ingress_controller" {
  metadata {
    name      = "ingress-nginx-controller"
    namespace = "ingress-nginx"
  }
}

resource "kubernetes_ingress_v1" "grafana" {
  metadata {
    name      = "grafana"
    namespace = var.namespace

    annotations = {
      "nginx.ingress.kubernetes.io/whitelist-source-range" = join(",", var.allowed_cidrs)
      "nginx.ingress.kubernetes.io/ssl-redirect"           = "false"
      "nginx.ingress.kubernetes.io/proxy-read-timeout"     = "300"
      "nginx.ingress.kubernetes.io/proxy-send-timeout"     = "300"
    }
  }

  spec {
    ingress_class_name = var.ingress_class_name

    rule {
      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = "grafana"
              port {
                number = 80
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.grafana]
}
