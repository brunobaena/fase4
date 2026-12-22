# Loki em modo SingleBinary (um unico pod com todos os componentes) + Promtail como DaemonSet
# coletando /var/log/pods de todos os nodes. Sem EBS CSI no cluster, o armazenamento e emptyDir.
resource "helm_release" "loki" {
  name             = "loki"
  repository       = "https://grafana.github.io/helm-charts"
  chart            = "loki"
  version          = var.chart_version != "" ? var.chart_version : null
  namespace        = var.namespace
  create_namespace = true

  atomic          = true
  cleanup_on_fail = true
  # Sem upgrade_install: com ele o provider consulta o cluster no plan para descobrir a
  # release instalada e o plan falha com "Kubernetes cluster unreachable" quando o EKS
  # ainda nao existe (mesmo apply). Para adotar uma release orfa, use terraform import.
  wait    = true
  timeout = 900

  values = [yamlencode({
    fullnameOverride = "loki"
    deploymentMode   = "SingleBinary"

    loki = {
      auth_enabled = false

      commonConfig = {
        replication_factor = 1
      }

      storage = {
        type = "filesystem"
      }

      schemaConfig = {
        configs = [
          {
            from         = "2024-04-01"
            store        = "tsdb"
            object_store = "filesystem"
            schema       = "v13"
            index = {
              prefix = "loki_index_"
              period = "24h"
            }
          },
        ]
      }

      limits_config = {
        retention_period = var.retention_period

        # Necessario para o endpoint /otlp/v1/logs usado pelo OTel Collector.
        allow_structured_metadata = true
      }

      compactor = {
        retention_enabled    = true
        delete_request_store = "filesystem"
      }
    }

    singleBinary = {
      replicas = 1

      persistence = {
        enabled = false
      }

      # O chart nao cria volume para /var/loki quando persistence.enabled = false, e o
      # container roda com readOnlyRootFilesystem = true. Sem este emptyDir o Loki falha ao
      # criar /var/loki/wal e /var/loki/chunks ("read-only file system"), o pod entra em
      # CrashLoopBackOff e o helm wait estoura o timeout.
      extraVolumes = [
        {
          name     = "storage"
          emptyDir = {}
        },
      ]

      extraVolumeMounts = [
        {
          name      = "storage"
          mountPath = "/var/loki"
        },
      ]

      # Mantem o heap abaixo do limit de 1Gi para evitar OOMKilled durante o startup.
      extraEnv = [
        {
          name  = "GOMEMLIMIT"
          value = "900MiB"
        },
      ]

      resources = {
        requests = {
          cpu    = "100m"
          memory = "256Mi"
        }
        limits = {
          cpu    = "500m"
          memory = "1Gi"
        }
      }
    }

    # Modos distribuidos desligados: o SingleBinary assume read/write/backend.
    read = {
      replicas = 0
    }

    write = {
      replicas = 0
    }

    backend = {
      replicas = 0
    }

    chunksCache = {
      enabled = false
    }

    resultsCache = {
      enabled = false
    }

    gateway = {
      enabled = false
    }

    lokiCanary = {
      enabled = false
    }

    test = {
      enabled = false
    }
  })]
}

# Promtail: chart congelado (o sucessor e o Grafana Alloy), mantido por ser o coletor que o Loki
# documenta para Kubernetes. Publica em http://loki.<namespace>.svc.cluster.local:3100.
resource "helm_release" "promtail" {
  name       = "promtail"
  repository = "https://grafana.github.io/helm-charts"
  chart      = "promtail"
  version    = var.promtail_chart_version != "" ? var.promtail_chart_version : null
  namespace  = helm_release.loki.namespace

  atomic          = true
  cleanup_on_fail = true
  # Mesmo motivo do helm_release.loki: upgrade_install quebra o plan sem cluster.
  wait    = true
  timeout = 300

  values = [yamlencode({
    config = {
      clients = [
        {
          url = "http://loki.${helm_release.loki.namespace}.svc.cluster.local:3100/loki/api/v1/push"
        },
      ]
    }

    tolerations = [
      {
        operator = "Exists"
      },
    ]

    resources = {
      requests = {
        cpu    = "50m"
        memory = "64Mi"
      }
      limits = {
        cpu    = "200m"
        memory = "256Mi"
      }
    }
  })]
}
