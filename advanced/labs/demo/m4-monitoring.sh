#!/usr/bin/env bash
# Демонстрация модуля 4 «Мониторинг и журналы» (по ЛР 4). Всё на рабочей VM, node_exporter — на node1/node2.
# Перед показом остановите GitLab (шаг 6 модуля 3): ELK требует ~3,5 ГБ.
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 4. Мониторинг и журналы"
STEPS=("Метрики приложения: /metrics"
       "Prometheus: цели, exporters, PromQL"
       "Grafana: панели из provisioning"
       "Оповещения: узел недоступен, ошибки 5xx"
       "ELK: журналы «Каталога» в Kibana"
       "Остановка")

M="$DEMO_HOME/lab4"
step1() {
  workdir lab4; cp -rf "$COURSE_LABS/lab4/." .
  run 'docker image inspect catalog:1.0 >/dev/null 2>&1 || docker build -q -t catalog:1.0 $COURSE_LABS/app'
  run 'ansible-playbook -i ~/labs/lab3/inventory.ini ansible/node-exporter.yml | tail -4'
  cd monitoring || return
  run 'docker compose up -d && docker compose ps'
  run 'sleep 5; curl -s localhost:8000/metrics | grep -E "^app_|^# (HELP|TYPE) app_" | head -20'
}

step2() {
  cd "$M/monitoring" || return
  run cat prometheus/prometheus.yml
  run "sleep 15; curl -s localhost:9090/api/v1/targets | jq -r '.data.activeTargets[] | \"\(.labels.job)\t\(.scrapeUrl)\t\(.health)\"'"
  browser 9090 /targets
  run "bash $M/load/load.sh http://localhost:8000 45 4 >/dev/null & sleep 40; curl -s 'localhost:9090/api/v1/query' --data-urlencode 'query=sum by (status) (rate(app_requests_total[1m]))' | jq -c '.data.result[] | [.metric.status, .value[1]]'"
  run cat prometheus/rules/recording.yml
}

step3() {
  browser 3000 "/dashboards  (admin / devops)"
  cd "$M/monitoring" || return
  run 'ls grafana/provisioning/*/ grafana/dashboards/'
  run cat grafana/provisioning/datasources/*.yml
  run "curl -s -u admin:devops 'localhost:3000/api/search?type=dash-db' | jq -r '.[].title'"
}

step4() {
  cd "$M/monitoring" || return
  run cat prometheus/rules/alerts.yml
  run cat alertmanager/alertmanager.yml
  say "Останавливаем node_exporter на node2 — через ~1 мин InstanceDown"
  run 'ssh node2 sudo systemctl stop node_exporter'
  browser 9090 /alerts
  run_watch 'docker compose logs -f alert-receiver'
  run 'ssh node2 sudo systemctl start node_exporter'
  say "Ошибки 5xx: перезапускаем «Каталог» с FAIL_RATE=0.5 и даём нагрузку"
  run 'FAIL_RATE=0.5 docker compose up -d catalog && bash ../load/load.sh http://localhost:8000 150 4 >/dev/null &'
  browser 9093
}

step5() {
  cd "$M/elk" || return
  run cat compose.yaml
  run cat logstash/pipeline/catalog.conf
  run_watch 'docker compose up -d && docker compose ps && until curl -s localhost:9200/_cluster/health | grep -q status; do sleep 5; done; curl -s localhost:9200/_cluster/health | jq .status'
  run 'bash ../load/load.sh http://localhost:8000 20 2 >/dev/null; sleep 15; curl -s "localhost:9200/_cat/indices/catalog-*?v"'
  run "curl -s 'localhost:9200/catalog-logs-*/_search?size=2&q=http.status:500' | jq '.hits.hits[]._source | {\"@timestamp\", message, http}'"
  browser 5601 "  → Discover, data view catalog-logs-*, запрос KQL: http.status >= 500"
}

step6() {
  cd "$M/monitoring" && run 'FAIL_RATE=0 docker compose up -d catalog'
  run 'cd $M/elk && docker compose stop; cd $M/monitoring && docker compose stop'
  run free -h
}

demo_main "$@"
