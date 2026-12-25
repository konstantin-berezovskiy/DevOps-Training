# Шаблон: setup.sh подставляет вместо CLUSTER адрес API-сервера и создаёт prometheus.yml
global: { scrape_interval: 15s, evaluation_interval: 15s }
rule_files: [rules/*.yml]
alerting:
  alertmanagers: [{ static_configs: [{ targets: ["alertmanager:9093"] }] }]

scrape_configs:
  - job_name: prometheus
    static_configs: [{ targets: ["localhost:9090"] }]

  # node_exporter на узлах кластера
  - job_name: node
    file_sd_configs: [{ files: [targets/nodes.json] }]

  # Поды с аннотацией prometheus.io/scrape. Prometheus снаружи кластера не видит адреса подов,
  # поэтому находит их через API и читает метрики через прокси API-сервера.
  - job_name: pods
    scheme: https
    authorization: { credentials_file: targets/token }
    tls_config: { ca_file: targets/ca.crt }
    kubernetes_sd_configs:
      - role: pod
        api_server: https://CLUSTER
        authorization: { credentials_file: targets/token }
        tls_config: { ca_file: targets/ca.crt }
    relabel_configs:
      - { source_labels: [__meta_kubernetes_pod_annotation_prometheus_io_scrape], regex: "true", action: keep }
      - { source_labels: [__meta_kubernetes_pod_phase], regex: Running, action: keep }
      - source_labels: [__meta_kubernetes_namespace, __meta_kubernetes_pod_name, __meta_kubernetes_pod_annotation_prometheus_io_port]
        regex: (.+);(.+);(.+)
        target_label: __metrics_path__
        replacement: /api/v1/namespaces/$1/pods/$2:$3/proxy/metrics
      - { target_label: __address__, replacement: CLUSTER }
      - { source_labels: [__meta_kubernetes_pod_name], target_label: instance }
      - { source_labels: [__meta_kubernetes_pod_label_app], target_label: app }
      - { source_labels: [__meta_kubernetes_pod_label_env], target_label: env }
      - { source_labels: [__meta_kubernetes_pod_node_name], target_label: node }
