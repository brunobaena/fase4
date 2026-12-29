# OTel Collector como peca central de telemetria: recebe OTLP (gRPC 4317 / HTTP 4318) dos
# microsservicos e roteia cada sinal para o backend correto:
#   metricas -> Prometheus (remote write)
#   logs     -> Loki (OTLP)
#   traces   -> New Relic (APM)
# A license key do New Relic vem de um Secret do Kubernetes (criado pelo ExternalSecret em
# k8s/observability). Este modulo armazena apenas a referencia ao Secret.
resource "helm_release" "otel_collector" {
  name             = "otel-collector"
  repository       = "https://open-telemetry.github.io/opentelemetry-helm-charts"
  chart            = "opentelemetry-collector"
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
    mode = "deployment"

    image = {
      repository = "otel/opentelemetry-collector-contrib"
    }

    command = {
      name = "otelcol-contrib"
    }

    annotations = {
      "secret.reloader.stakater.com/reload" = var.license_secret_name
    }

    replicaCount = 1

    resources = {
      requests = {
        cpu    = "50m"
        memory = "128Mi"
      }
      limits = {
        cpu    = "300m"
        memory = "512Mi"
      }
    }

    # O chart espera ports como mapa indexado pelo nome da porta (nao lista).
    # Apenas OTLP e usado; Jaeger e Zipkin vem habilitados por padrao no chart.
    ports = {
      otlp = {
        enabled       = true
        containerPort = 4317
        servicePort   = 4317
        protocol      = "TCP"
        appProtocol   = "grpc"
      }
      otlp-http = {
        enabled       = true
        containerPort = 4318
        servicePort   = 4318
        protocol      = "TCP"
      }
      jaeger-compact = {
        enabled = false
      }
      jaeger-thrift = {
        enabled = false
      }
      jaeger-grpc = {
        enabled = false
      }
      zipkin = {
        enabled = false
      }
    }

    extraEnvs = [
      {
        name = "NEW_RELIC_LICENSE_KEY"
        valueFrom = {
          secretKeyRef = {
            name = var.license_secret_name
            key  = var.license_secret_key
            # O Secret e criado pelo ExternalSecret (ArgoCD) depois deste helm_release.
            # Sem optional=true o pod ficaria em CreateContainerConfigError e o helm wait falharia.
            optional = true
          }
        }
      },
    ]

    config = {
      receivers = {
        otlp = {
          protocols = {
            grpc = {
              endpoint = "0.0.0.0:4317"
            }
            http = {
              endpoint = "0.0.0.0:4318"
            }
          }
        }
      }

      processors = {
        memory_limiter = {
          check_interval         = "5s"
          limit_percentage       = 80
          spike_limit_percentage = 25
        }

        "attributes/http" = {
          actions = [
            { key = "url.query", action = "delete" },
            { key = "http.target", action = "delete" },
          ]
        }

        # Carimba o cluster em todo sinal para separar os dados no New Relic.
        resource = {
          attributes = [
            {
              key    = "cluster"
              value  = var.cluster_name
              action = "upsert"
            },
            {
              key    = "k8s.cluster.name"
              value  = var.cluster_name
              action = "upsert"
            },
          ]
        }

        batch = {
          timeout         = "5s"
          send_batch_size = 1024
        }
      }

      exporters = {
        # Prometheus roda com enableRemoteWriteReceiver=true (modules/prometheus).
        prometheus_remote_write = {
          http = {
            endpoint = "http://kube-prometheus-stack-prometheus.${var.namespace}.svc.cluster.local:9090/api/v1/write"
          }
          resource_constant_labels = {
            included = ["service.name", "service.namespace", "k8s.namespace.name", "k8s.cluster.name", "deployment.environment.name"]
          }
        }

        "otlp_http/newrelic" = {
          endpoint = var.newrelic_otlp_endpoint
          headers = {
            api-key = "$${env:NEW_RELIC_LICENSE_KEY}"
          }
        }

        "otlp_http/loki" = {
          endpoint = "http://loki.${var.namespace}.svc.cluster.local:3100/otlp"
        }
      }

      service = {
        pipelines = {
          metrics = {
            receivers  = ["otlp"]
            processors = ["memory_limiter", "resource", "batch"]
            exporters  = ["prometheus_remote_write"]
          }
          logs = {
            receivers  = ["otlp"]
            processors = ["memory_limiter", "resource", "batch"]
            exporters  = ["otlp_http/loki"]
          }
          traces = {
            receivers  = ["otlp"]
            processors = ["memory_limiter", "resource", "attributes/http", "batch"]
            exporters  = ["otlp_http/newrelic"]
          }
        }
      }
    }
  })]
}
