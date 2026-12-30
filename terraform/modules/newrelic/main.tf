# Integracao Kubernetes do New Relic (chart nr-k8s-otel-collector): coleta metricas de cluster,
# eventos e logs de infraestrutura e envia ao New Relic. A telemetria das aplicacoes
# passa pelo Collector em modules/otel-collector.
#
# A license key e gravada no Secrets Manager e injetada via set_sensitive, sem aparecer no values.
# O chart 0.16.x nao possui a chave "region" (o --set region=US do comando oficial e inerte): a regiao
# so influencia o endpoint OTLP, configurado em modules/otel-collector.
resource "aws_secretsmanager_secret" "license_key" {
  count = var.license_key != "" ? 1 : 0

  name                    = "${var.project_name}/newrelic-license-key"
  description             = "License key do New Relic usada pelo OTel Collector e pelo nr-k8s-otel-collector"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "license_key" {
  count = var.license_key != "" ? 1 : 0

  secret_id     = aws_secretsmanager_secret.license_key[0].id
  secret_string = var.license_key
}

# User API key (NRAK-) usada pelo Grafana para consultar o New Relic via NerdGraph.
# E diferente da license key: a license key so serve para ingerir dados.
resource "aws_secretsmanager_secret" "user_api_key" {
  count = var.user_api_key != "" ? 1 : 0

  name                    = "${var.project_name}/newrelic-user-api-key"
  description             = "User API key do New Relic usada pelo datasource do Grafana"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "user_api_key" {
  count = var.user_api_key != "" ? 1 : 0

  secret_id     = aws_secretsmanager_secret.user_api_key[0].id
  secret_string = var.user_api_key
}

resource "helm_release" "newrelic" {
  name             = "nr-k8s-otel-collector"
  repository       = "https://helm-charts.newrelic.com"
  chart            = "nr-k8s-otel-collector"
  version          = var.chart_version != "" ? var.chart_version : null
  namespace        = var.namespace
  create_namespace = true

  atomic          = true
  cleanup_on_fail = true
  wait            = true
  timeout         = 600

  values = concat([yamlencode({
    daemonset = {
      # Os pods coletam métricas e logs do Kubernetes sem depender de metadados da EC2.
      # O nome do cluster continua definido pelo parâmetro cluster do chart.
      extraArgs = ["--config=yaml:processors::resource_detection/cloudproviders::detectors: [env]"]
    }
    })], length(var.otel_application_containers) == 0 ? [] : [yamlencode({
    processors = {
      "filter/otel_applications" = {
        error_mode = "ignore"
        logs = {
          log_record = [
            "IsMatch(resource.attributes[\"k8s.container.name\"], \"^(${join("|", var.otel_application_containers)})$\")",
          ]
        }
      }
    }
    logsPipeline = {
      collectorIngress = {
        processors = ["filter/otel_applications"]
      }
    }
  })])

  set = [
    {
      name  = "cluster"
      value = var.cluster_name
    },
    {
      name  = "lowDataMode"
      value = tostring(var.low_data_mode)
    },
    {
      name  = "enable_atp"
      value = tostring(var.enable_atp)
    },
  ]

  set_sensitive = [
    {
      name  = "licenseKey"
      value = var.license_key
    },
  ]
}
