"""Модуль 4. Мониторинг и логирование — слайды. Запуск:
python module4.py <шаблон AZ-401 .pptx> <выходной .pptx>
"""
from _common import new_deck, save

d = new_deck("Модуль 4. Мониторинг и журналы")

d.title("Модуль 4. Мониторинг и логирование",
        "Prometheus, Grafana, Alertmanager, ELK Stack",
        notes="Перед модулем остановите GitLab на рабочих VM (docker compose stop): ELK и мониторинг вместе с GitLab не помещаются в 16 ГБ.")

d.objectives("Цели модуля", "После изучения модуля вы сможете:", [
    "Объяснить три сигнала наблюдаемости: метрики, журналы, трассировки",
    "Настроить Prometheus: сбор метрик, exporters, обнаружение целей",
    "Писать запросы PromQL, правила записи и оповещений",
    "Строить панели Grafana и маршрутизировать оповещения в Alertmanager",
    "Собирать, разбирать и искать журналы в ELK Stack",
])

d.table("План модуля", "8 академических часов: 3 теории + 5 практики", ["Блок", "Содержание", "Время"], [
    ["1. Наблюдаемость", "Метрики, журналы, трассировки; USE, RED, SLO", "25 мин"],
    ["2. Prometheus", "Модель данных, сбор, exporters, PromQL, правила", "55 мин"],
    ["3. Grafana и Alertmanager", "Источники, панели, provisioning, маршруты оповещений", "30 мин"],
    ["4. ELK Stack", "Elasticsearch, Logstash, Kibana, Beats; структурные журналы", "25 мин"],
    ["ЛР 4", "Мониторинг и журналы «Каталога»", "5 ак. ч."],
], col_w=[3.3, 6.75, 2.0])

d.section("Наблюдаемость", None)

d.cards("Три сигнала", None, [
    ("Метрики", "Числа во времени: RPS, ошибки, задержка, CPU. Дёшево хранить, удобно для оповещений"),
    ("Журналы", "События с подробностями: что именно случилось с конкретным запросом"),
    ("Трассировки", "Путь запроса через сервисы: где теряется время. OpenTelemetry, Jaeger, Tempo"),
], notes="Метрика говорит, ЧТО сломалось; журнал — ПОЧЕМУ; трассировка — ГДЕ в цепочке.")

d.two_col("Что измерять", "Методы USE и RED",
    ("USE — ресурсы", ["Utilization — загрузка", "Saturation — очередь, насыщение", "Errors — ошибки", "Для CPU, памяти, дисков, сети"]),
    ("RED — сервисы", ["Rate — запросов в секунду", "Errors — доля ошибок", "Duration — задержка (p95, p99)", "Для API и веб-приложений"]),
    notes="Четыре «золотых сигнала» Google SRE: latency, traffic, errors, saturation — по сути RED + saturation.")

d.bullets("SLI, SLO, SLA", "От метрики к обязательству", [
    "SLI — измеряемый показатель: доля успешных запросов, p95 задержки",
    "SLO — цель: 99,5 % запросов за 30 дней быстрее 300 мс",
    "SLA — договор с последствиями для клиента",
    "Бюджет ошибок = 100 % − SLO: можно тратить на выпуски",
    "Оповещать стоит о нарушении SLO, а не о каждом всплеске CPU",
], visual=("stat", "99,9 %", "≈ 43 минуты простоя в месяц"))

d.section("Prometheus", "Сбор и хранение метрик")

d.stack("Архитектура Prometheus", None,
    ("Сбор", ["Приложение /metrics", ["node_exporter", "cAdvisor"], "Prometheus: scrape каждые 15 с", "TSDB на диске"], [0, 1, 2, 3]),
    ("Использование", ["Grafana — панели", "PromQL — запросы", "Правила записи и оповещений", "Alertmanager → почта, чат, webhook"], [0, 1, 2, 3]),
    notes="Модель pull: Prometheus сам опрашивает цели. Для коротких задач — Pushgateway. Долгое хранение — Thanos, Mimir, VictoriaMetrics.")

d.code("Модель данных и типы метрик", None, """# HELP app_requests_total Запросы к API
# TYPE app_requests_total counter
app_requests_total{method="GET",endpoint="/api/items",status="200"} 1027
app_requests_total{method="GET",endpoint="/api/items",status="500"} 12

# TYPE app_request_duration_seconds histogram
app_request_duration_seconds_bucket{le="0.1"} 980
app_request_duration_seconds_bucket{le="0.5"} 1035
app_request_duration_seconds_bucket{le="+Inf"} 1039

# TYPE app_items gauge
app_items 42""", side=[
    "Временной ряд = имя + метки",
    "counter — только растёт",
    "gauge — текущее значение",
    "histogram — распределение по корзинам",
    "Метки с большой кардинальностью (user_id) — нельзя",
])

d.code("Конфигурация сбора", "prometheus.yml", """global:
  scrape_interval: 15s
rule_files: [rules/*.yml]
alerting:
  alertmanagers:
    - static_configs: [{ targets: [alertmanager:9093] }]
scrape_configs:
  - job_name: node
    file_sd_configs:
      - files: [targets/nodes.yml]
  - job_name: cadvisor
    static_configs: [{ targets: [cadvisor:8080] }]
  - job_name: catalog
    static_configs: [{ targets: [catalog:8000] }]
    file_sd_configs:
      - files: [targets/catalog.yml]""", side=[
    "static_configs — список вручную",
    "file_sd — файл, который пишет Ansible/Terraform, перечитывается сам",
    "kubernetes_sd, azure_sd, consul_sd — из API",
    "Перезагрузка: POST /-/reload",
])

d.table("PromQL", "Основные приёмы", ["Запрос", "Смысл"], [
    ["up == 0", "Недоступные цели"],
    ["rate(app_requests_total[5m])", "Запросов в секунду за 5 минут"],
    ["sum by (status) (rate(app_requests_total[5m]))", "RPS в разрезе кода ответа"],
    ["sum(rate(...{status=~\"5..\"}[5m])) / sum(rate(...[5m]))", "Доля ошибок 5xx"],
    ["histogram_quantile(0.95, sum by (le) (rate(..._bucket[5m])))", "95-й перцентиль задержки"],
    ["100 - avg by (instance)(rate(node_cpu_seconds_total{mode=\"idle\"}[5m]))*100", "Загрузка CPU, %"],
], col_w=[7.0, 5.05], size=12, notes="rate — только для counter. Для gauge — avg_over_time, deriv, predict_linear.")

d.code("Правила записи и оповещений", None, """groups:
  - name: catalog
    rules:
      - record: job:app_errors:ratio5m
        expr: sum by (job) (rate(app_requests_total{status=~"5.."}[5m]))
            / sum by (job) (rate(app_requests_total[5m]))

      - alert: CatalogHighErrorRate
        expr: job:app_errors:ratio5m > 0.05
        for: 2m
        labels: { severity: critical }
        annotations:
          summary: "Ошибок {{ $value | humanizePercentage }}" """, side=[
    "record — заранее вычисленный ряд для панелей и оповещений",
    "for — условие держится 2 минуты (нет ложных срабатываний)",
    "Состояния: inactive → pending → firing",
    "promtool check rules — проверка в CI",
])

d.section("Grafana и Alertmanager", None)

d.bullets("Grafana", "Визуализация и не только", [
    "Источники данных: Prometheus, Loki, Elasticsearch, SQL, облака",
    "Панели: time series, stat, gauge, table, heatmap, логи",
    "Переменные панелей: выбор окружения или экземпляра",
    "Provisioning: источники и панели из файлов в Git",
    "Готовые панели grafana.com: Node Exporter Full (1860)",
], visual=("code", """# provisioning/datasources/ds.yml
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    uid: prometheus
    url: http://prometheus:9090
    isDefault: true"""))

d.process("Путь оповещения", None, [
    ("Правило", "Prometheus вычисляет каждые 15 с"),
    ("Firing", "Условие держится for"),
    ("Alertmanager", "Группировка, подавление, тишина"),
    ("Маршрут", "По меткам severity, team"),
    ("Получатель", "Почта, Telegram, Slack, webhook"),
], caption="В ЛР 4 получатель — webhook, журнал которого видно в docker compose logs alert-receiver")

d.section("ELK Stack", "Централизованные журналы")

d.stack("ELK и Beats", None,
    ("Поток журналов", ["Контейнеры: stdout в JSON", "Filebeat: сбор и метаданные Docker", "Logstash: разбор, обогащение", "Elasticsearch: индексы catalog-logs-*"], [0, 1, 2, 3]),
    ("Использование", ["Kibana Discover — поиск", "KQL: http.status >= 500", "Визуализации и панели", "Оповещения, ML (платные)"], [0, 1, 2, 3]),
    notes="Альтернативы: OpenSearch (форк), Grafana Loki (дешевле, индексирует только метки), облачные Azure Monitor Logs, CloudWatch.")

d.code("Структурные журналы и Logstash", None, """{"@timestamp": "2026-12-21T10:15:02Z", "level": "ERROR",
 "service": "catalog", "version": "1.0",
 "http": {"method": "GET", "path": "/api/items", "status": 500,
          "duration_ms": 3.1}, "message": "request failed"}

filter {
  json { source => "message" }
  if [http][status] >= 500 { mutate { add_tag => ["server_error"] } }
}
output {
  elasticsearch {
    hosts => ["http://elasticsearch:9200"]
    index => "catalog-logs-%{+YYYY.MM.dd}"
  }
}""", side=[
    "JSON вместо текста — не нужны grok-шаблоны",
    "Одинаковые поля во всех сервисах",
    "Индекс на день: удобно удалять старое (ILM)",
    "Не пишите в журнал пароли и персональные данные",
], size=12)

d.table("Метрики или журналы?", None, ["Вопрос", "Инструмент"], [
    ["Растёт ли доля ошибок?", "Prometheus: job:app_errors:ratio5m"],
    ["Какие именно запросы падают и почему?", "Kibana: http.status >= 500, поле message"],
    ["Хватает ли памяти контейнерам?", "cAdvisor + Grafana"],
    ["Кто удалил товар в 10:15?", "Kibana: http.method: DELETE"],
    ["Разбудить дежурного ночью", "Alertmanager по правилу на SLO"],
], col_w=[5.6, 6.45])

d.process("ЛР 4: что предстоит сделать", "5 академических часов", [
    ("Prometheus", "Цели, exporters, PromQL"),
    ("Правила", "Запись и оповещения"),
    ("Grafana", "Панели из provisioning и свои"),
    ("Оповещения", "Сбой узла и ошибки"),
    ("ELK", "Журналы «Каталога» в Kibana"),
], caption="Порты: Prometheus 9090, Alertmanager 9093, Grafana 3000, Kibana 5601")

d.quiz("Проверка знаний (1/3)", "Какой запрос даёт число запросов в секунду по счётчику?", [
    "app_requests_total",
    "rate(app_requests_total[5m])",
    "avg(app_requests_total)",
    "histogram_quantile(0.95, app_requests_total)",
], notes="Правильный ответ: Б.")

d.quiz("Проверка знаний (2/3)", "Зачем в правиле оповещения параметр for: 2m?", [
    "Отправлять оповещение каждые 2 минуты",
    "Хранить метрики 2 минуты",
    "Срабатывать, только если условие держится 2 минуты",
    "Ждать 2 минуты после запуска Prometheus",
], notes="Правильный ответ: В.")

d.quiz("Проверка знаний (3/3)", "Какой компонент ELK отвечает за разбор и обогащение журналов?", [
    "Kibana",
    "Logstash",
    "Elasticsearch",
    "Alertmanager",
], notes="Правильный ответ: Б.")

d.cards("Итоги модуля", None, [
    ("Наблюдаемость", "Метрики, журналы, трассировки; USE, RED, SLO"),
    ("Prometheus", "Сбор, PromQL, правила записи и оповещений"),
    ("Grafana и Alertmanager", "Панели как код, маршруты оповещений"),
    ("ELK", "Структурные журналы, Logstash, поиск в Kibana"),
], numbered=True, notes="Следующий модуль: Kubernetes — запускаем «Каталог» в кластере.")

save(d)
