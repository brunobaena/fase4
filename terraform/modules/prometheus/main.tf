# kube-prometheus-stack: Prometheus Operator + Prometheus + node-exporter + kube-state-metrics.
# O Grafana embutido no chart fica desligado (modules/grafana instala a instancia usada pelo projeto)
# e o Alertmanager tambem (nao faz parte do escopo de observabilidade desta fase).
resource "helm_release" "prometheus" {
  name             = "prometheus"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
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
    fullnameOverride = "kube-prometheus-stack"

    alertmanager = {
      enabled = false
    }

    grafana = {
      enabled = false
    }

    prometheus = {
      prometheusSpec = {
        retention     = var.retention
        retentionSize = var.retention_size

        resources = {
          requests = {
            cpu    = "100m"
            memory = "512Mi"
          }
          limits = {
            cpu    = "500m"
            memory = "1Gi"
          }
        }

        # O padrao do chart so aceita ServiceMonitor/PodMonitor/PrometheusRule com label release=<release>.
        # Desligar o filtro permite que os manifests de k8s/observability (aplicados pelo ArgoCD) sejam raspados.
        serviceMonitorSelectorNilUsesHelmValues = false
        podMonitorSelectorNilUsesHelmValues     = false
        probeSelectorNilUsesHelmValues          = false
        ruleSelectorNilUsesHelmValues           = false

        # Aceita remote write do OTel Collector (modules/otel-collector envia metricas OTLP para /api/v1/write).
        enableRemoteWriteReceiver = true

        # O cluster nao tem EBS CSI nem StorageClass default: o TSDB fica em emptyDir (sem PVC Pending).
        storageSpec = {}
      }
    }

    prometheusOperator = {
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
    }

    kubeStateMetrics = {
      enabled = true
    }

    nodeExporter = {
      enabled = true
    }

    defaultRules = {
      create = true
    }
  })]
}
