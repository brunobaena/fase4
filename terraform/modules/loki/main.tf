# Loki em modo SingleBinary (um unico pod com todos os componentes) + Grafana Alloy como DaemonSet
# coletando os logs de infraestrutura. Sem EBS CSI no cluster, o armazenamento e emptyDir.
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

      distributor = {
        otlp_config = {
          default_resource_attributes_as_index_labels = ["service.name", "service.namespace", "k8s.namespace.name", "k8s.cluster.name"]
        }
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

# Grafana Alloy: sucessor do Promtail (chart promtail esta deprecated). DaemonSet que le os logs
# dos pods pela API do Kubernetes (loki.source.kubernetes) e publica em
# http://loki.<namespace>.svc.cluster.local:3100. Nao usa hostPath, entao nao depende de
# /var/log/pods nem de privileged.
resource "helm_release" "alloy" {
  name       = "alloy"
  repository = "https://grafana.github.io/helm-charts"
  chart      = "alloy"
  version    = var.alloy_chart_version != "" ? var.alloy_chart_version : null
  namespace  = helm_release.loki.namespace

  atomic          = true
  cleanup_on_fail = true
  # Mesmo motivo do helm_release.loki: upgrade_install quebra o plan sem cluster.
  wait    = true
  timeout = 600

  values = [yamlencode({
    controller = {
      type = "daemonset"

      # DaemonSet fica preso ao seu node (NodeAffinity): o Cluster Autoscaler nao resolve
      # "Too many pods" para ele, porque um node novo nao ajuda o pod de um node cheio.
      # Com prioridade alta o scheduler preempta um pod comum no node, que volta Pending,
      # e esse sim dispara o scale-up do autoscaler.
      priorityClassName = "system-node-critical"

      tolerations = [
        {
          operator = "Exists"
        },
      ]
    }

    alloy = {
      resources = {
        requests = {
          cpu    = "50m"
          memory = "128Mi"
        }
        limits = {
          cpu    = "300m"
          memory = "256Mi"
        }
      }

      # O chart passa este conteudo por tpl: nao use "{{" aqui.
      configMap = {
        content = <<-EOT
          discovery.kubernetes "pods" {
            role = "pod"
          }

          discovery.relabel "pods" {
            targets = discovery.kubernetes.pods.targets

          %{if length(var.otel_application_containers) > 0~}
            rule {
              action        = "drop"
              source_labels = ["__meta_kubernetes_pod_container_name"]
              regex         = "${join("|", var.otel_application_containers)}"
            }
          %{endif~}
            rule {
              source_labels = ["__meta_kubernetes_namespace"]
              target_label  = "namespace"
            }

            rule {
              source_labels = ["__meta_kubernetes_pod_name"]
              target_label  = "pod"
            }

            rule {
              source_labels = ["__meta_kubernetes_pod_container_name"]
              target_label  = "container"
            }

            rule {
              source_labels = ["__meta_kubernetes_pod_node_name"]
              target_label  = "node"
            }

            rule {
              source_labels = ["__meta_kubernetes_pod_label_app"]
              target_label  = "app"
            }
          }

          loki.source.kubernetes "pods" {
            targets    = discovery.relabel.pods.output
            forward_to = [loki.write.default.receiver]
          }

          loki.write "default" {
            endpoint {
              url = "http://loki.${helm_release.loki.namespace}.svc.cluster.local:3100/loki/api/v1/push"
            }
          }
        EOT
      }
    }
  })]
}
