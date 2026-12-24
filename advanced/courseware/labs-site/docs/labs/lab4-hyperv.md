# ЛР 4 (Hyper-V). Мониторинг: Prometheus и Grafana, журналы в ELK Stack

**Время:** 5 академических часов · **Стенд:** локальные VM Hyper-V: `workstation` (Prometheus, Grafana, ELK), `node1`, `node2` (node_exporter, приложение из ЛР 3) · **Модуль:** 4. Мониторинг в DevOps

!!! info "Локальный стенд"
    Вариант [ЛР 4](lab4.md) для VM Hyper-V на серверах 214 и 223: `workstation` (192.168.56.10), `node1` (.11), `node2` (.12). Azure не нужен. Подключение, адреса и память — на странице [Локальный стенд Hyper-V](../stand-hyperv.md).

## Цели

После выполнения работы вы сможете:

- запустить Prometheus, Alertmanager и Grafana и подключить к ним цели: ОС, контейнеры, приложение;
- установить node_exporter на серверы с помощью Ansible и подключить их через file-based service discovery;
- писать запросы PromQL: `rate`, агрегирование, `histogram_quantile`, правила записи (recording rules);
- описывать правила оповещений и доставлять уведомления через Alertmanager;
- строить дашборды Grafana и импортировать готовые;
- собирать журналы контейнеров в Elasticsearch через Filebeat и Logstash и искать по ним в Kibana.

## Схема работы

```text
 workstation                                                         node1, node2
 ┌────────────────────────── monitoring ─────────────────────────┐   ┌─────────────────────┐
 │ Prometheus :9090 ── опрос /metrics каждые 15 с ───────────────┼──►│ node_exporter :9100 │
 │   ├─► node-exporter, cAdvisor (контейнеры), catalog :8000     │   │ catalog :8000 (ЛР 3)│
 │   └─► Alertmanager :9093 ──► alert-receiver (журнал)          │   └─────────────────────┘
 │ Grafana :3000  ◄── запросы PromQL                             │
 └───────────────────────────────────────────────────────────────┘
 ┌──────────────────────────── elk ──────────────────────────────┐
 │ Filebeat ── журналы контейнеров (метка logging=elk) ──►       │
 │   Logstash :5044 (разбор JSON) ──► Elasticsearch :9200 ──►    │
 │   Kibana :5601                                                │
 └───────────────────────────────────────────────────────────────┘
```

Grafana, Prometheus, Alertmanager и Kibana открываются в браузере на сервере 214 / 223 по адресу `http://192.168.56.10:<порт>`.

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка | 10 мин |
| 1 | Prometheus: цели и метрики | 35 мин |
| 2 | PromQL | 35 мин |
| 3 | node_exporter на узлах через Ansible | 25 мин |
| 4 | Оповещения: правила и Alertmanager | 35 мин |
| 5 | Grafana: дашборды | 30 мин |
| 6 | ELK: сбор и анализ журналов | 45 мин |
| 7 | Очистка | 10 мин |

Файлы — `~/course/advanced/labs/lab4`.

---

## Задание 0. Подготовка

Освободите память: остановите GitLab (данные сохраняются) и, если запущен, Minikube.

```bash
(cd ~/advanced/lab3/gitlab 2>/dev/null && docker compose stop)
minikube stop -p adv 2>/dev/null; minikube stop 2>/dev/null
free -h
mkdir -p ~/advanced && cp -r ~/course/advanced/labs/lab4 ~/advanced/
docker build -t catalog:1.0 ~/course/advanced/labs/app
cd ~/advanced/lab4 && tree
```

!!! success "Проверка задания 0"
    `free -h` показывает не меньше 8 ГБ в колонке `available`; образ `catalog:1.0` есть в `docker images`.

---

## Задание 1. Prometheus: цели и метрики

```bash
cd ~/advanced/lab4/monitoring
cat compose.yaml
cat prometheus/prometheus.yml
docker compose up -d
docker compose ps
```

Prometheus **сам опрашивает** (pull) HTTP-адреса `/metrics` своих целей. Посмотрите, что отдаёт приложение:

```bash
curl -s localhost:8000/metrics | grep -E "^# (HELP|TYPE) app_|^app_" | head -20
curl -s localhost:8000/api/items > /dev/null; curl -s localhost:8000/metrics | grep 'app_requests_total{'
```

Типы метрик: **counter** (`app_requests_total` — только растёт), **gauge** (`app_items` — любое значение), **histogram** (`app_request_duration_seconds_bucket` — распределение по корзинам).

Откройте `http://192.168.56.10:9090` → **Status → Target health**. Цели `node` и `catalog` на узлах пока в состоянии **DOWN**: node_exporter ещё не установлен (задание 3), приложения на узлах может не быть (разверните его конвейером ЛР 3 или пропустите).

```bash
curl -s localhost:9090/api/v1/targets | jq -r '.data.activeTargets[] | "\(.labels.job)\t\(.labels.instance)\t\(.health)"'
```

!!! success "Проверка задания 1"
    Цели `prometheus`, `node-exporter:9100`, `cadvisor:8080`, `catalog:8000` в состоянии **UP**.

---

## Задание 2. PromQL

Дайте приложению нагрузку в отдельном терминале:

```bash
~/advanced/lab4/load/load.sh http://localhost:8000 900 4
```

Выполните запросы на вкладке **Query** Prometheus (режим **Graph**):

| Запрос | Что показывает |
|---|---|
| `up` | доступность всех целей (1/0) |
| `app_requests_total` | счётчики по меткам `method`, `endpoint`, `status` |
| `rate(app_requests_total[1m])` | запросов в секунду за последнюю минуту |
| `sum by (endpoint) (rate(app_requests_total[1m]))` | агрегирование по одной метке |
| `sum(rate(app_requests_total{status=~"5.."}[5m])) / sum(rate(app_requests_total[5m]))` | доля ошибок |
| `histogram_quantile(0.95, sum by (le) (rate(app_request_duration_seconds_bucket[5m])))` | 95-й перцентиль времени ответа |
| `100 * (1 - avg by (host) (rate(node_cpu_seconds_total{mode="idle"}[2m])))` | загрузка CPU, % |
| `node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes` | доля свободной памяти |
| `topk(5, rate(container_cpu_usage_seconds_total{name!=""}[1m]))` | 5 самых нагруженных контейнеров (cAdvisor) |
| `job:app_requests:rate5m` | правило записи из `rules/recording.yml` |

!!! tip "rate и counter"
    Значение счётчика само по себе почти бесполезно: оно растёт с момента запуска процесса и сбрасывается при перезапуске. `rate()` вычисляет скорость роста и корректно обрабатывает сброс.

Правила записи заранее вычисляют тяжёлые выражения и сохраняют их как новые ряды — их используют дашборды и оповещения:

```bash
cat prometheus/rules/recording.yml
```

!!! success "Проверка задания 2"
    Запрос `sum by (endpoint) (rate(app_requests_total[1m]))` показывает три ряда: `/`, `/api/items`, `/api/items/<int:item_id>`.

---

## Задание 3. node_exporter на узлах через Ansible

```bash
cd ~/advanced/lab4/ansible
cat node-exporter.yml
ansible-playbook -i ~/labs/lab3/inventory.ini node-exporter.yml
curl -s node1:9100/metrics | grep -c ^node_
```

Цели узлов описаны в файле `prometheus/targets/nodes.yml` (секция `file_sd_configs`). Prometheus перечитывает такие файлы сам, без перезапуска: так удобно подключать серверы, которые создаёт Terraform или CMDB.

```bash
cat ../monitoring/prometheus/targets/nodes.yml
```

Изменения в самом `prometheus.yml` Prometheus применяет после перечитывания конфигурации. Добавьте всем целям job `node` метку окружения и перечитайте конфигурацию без перезапуска контейнера:

```bash
cd ~/advanced/lab4/monitoring
nano prometheus/prometheus.yml
#   - job_name: node
#     static_configs:
#       - targets: ["node-exporter:9100"]
#         labels: { host: workstation, env: lab }     # <- добавить env: lab
curl -s -X POST localhost:9090/-/reload && echo перечитано
```

В Prometheus выполните запрос `node_uname_info{env="lab"}`: метка появилась у цели рабочей VM.

!!! success "Проверка задания 3"
    На странице **Target health** цели `192.168.56.11:9100` и `192.168.56.12:9100` в состоянии **UP**; запрос `node_uname_info` возвращает три узла.

---

## Задание 4. Оповещения: правила и Alertmanager

```bash
cat prometheus/rules/alerts.yml
cat alertmanager/alertmanager.yml
docker compose logs -f alert-receiver &          # уведомления будут печататься здесь
```

- Правило (`alert`) — выражение PromQL; оповещение срабатывает, когда выражение возвращает ряды дольше `for`.
- Состояния: **inactive → pending → firing**. Смотрите вкладку **Alerts** Prometheus.
- Alertmanager группирует (`group_by`), подавляет (`inhibit_rules`), повторяет (`repeat_interval`) и маршрутизирует (`routes`) уведомления получателям: почта, Telegram, Slack, вебхук. Здесь получатель — вебхук `alert-receiver`, который печатает уведомления в журнал.

### 4.1. Недоступный узел

```bash
ssh node2 sudo systemctl stop node_exporter
```

Через 1-2 минуты `InstanceDown` перейдёт в **firing**, а в журнале `alert-receiver` появится строка `[FIRING] InstanceDown: 192.168.56.12:9100`. Откройте Alertmanager `http://192.168.56.10:9093`.

```bash
ssh node2 sudo systemctl start node_exporter     # через минуту — [RESOLVED]
```

### 4.2. Ошибки приложения

Перезапустите приложение с долей ошибок 50 % и дайте нагрузку:

```bash
FAIL_RATE=0.5 docker compose up -d catalog
~/advanced/lab4/load/load.sh http://localhost:8000 300 4
```

Через 3-4 минуты сработает `CatalogHighErrorRate`. Создайте тишину (silence) в Alertmanager на 1 час для этого оповещения и убедитесь, что повторные уведомления не приходят. Верните приложение в норму:

```bash
docker compose up -d catalog
```

!!! success "Проверка задания 4"
    В журнале `alert-receiver` есть строки `[FIRING]` и `[RESOLVED]` для `InstanceDown` и `[FIRING]` для `CatalogHighErrorRate`.

---

## Задание 5. Grafana: дашборды

Откройте `http://192.168.56.10:3000`, вход `admin` / `devops`.

1. **Connections → Data sources**: источники Prometheus и Alertmanager уже подключены файлами из `grafana/provisioning` — конфигурация Grafana тоже код.
2. **Dashboards → ЛР 4 → «Каталог: приложение и узлы»** — готовый дашборд из `grafana/dashboards/catalog.json`. Дайте нагрузку (`load.sh`) и посмотрите на графики.
3. Импортируйте общедоступный дашборд **Node Exporter Full**: **Dashboards → New → Import**, ID `1860`, источник Prometheus.
4. Создайте свою панель: **Dashboards → New dashboard → Add visualization**, запрос `sum by (status) (rate(app_requests_total[1m]))`, тип **Time series**, единицы `requests/sec`. Добавьте вторую панель типа **Stat** с запросом `count(up == 1)`. Сохраните дашборд.
5. Добавьте переменную дашборда: **Settings → Variables → New**, тип Query, `label_values(app_requests_total, env)`, и используйте её в запросе: `rate(app_requests_total{env="$env"}[1m])`.

!!! tip "Дашборд в Git"
    **Share → Export → Save to file** выгружает дашборд в JSON. Положите его в `grafana/dashboards/` — после `docker compose restart grafana` он появится у всех, кто запустит стек.

!!! success "Проверка задания 5"
    Дашборды «Каталог: приложение и узлы», «Node Exporter Full» и ваш собственный показывают данные.

---

## Задание 6. ELK: сбор и анализ журналов

Метрики отвечают на вопрос «что происходит», журналы — «почему». Приложение пишет журнал в формате JSON — по событию на строку:

```bash
docker compose -f ~/advanced/lab4/monitoring/compose.yaml logs --tail 3 catalog
```

### 6.1. Запуск

```bash
cd ~/advanced/lab4/elk
cat compose.yaml filebeat/filebeat.yml logstash/pipeline/catalog.conf
sysctl vm.max_map_count          # 262144 — требование Elasticsearch, задано на стенде
docker compose up -d
docker compose ps                # дождитесь elasticsearch (healthy), ~1 мин
curl -s localhost:9200 | jq '{name, version: .version.number}'
```

Путь события: **Filebeat** читает файлы журналов Docker (`/var/lib/docker/containers/*/*.log`), добавляет метаданные контейнера и оставляет только контейнеры с меткой `logging=elk` → **Logstash** разбирает JSON, приводит типы и помечает ошибки тегом `server_error` → **Elasticsearch** индексирует в `catalog-logs-ГГГГ.ММ.ДД`.

```bash
~/advanced/lab4/load/load.sh http://localhost:8000 60 2
curl -s 'localhost:9200/_cat/indices/catalog*?v'
curl -s 'localhost:9200/catalog-logs-*/_search?size=1&q=http.status:200' | jq '.hits.hits[0]._source'
```

### 6.2. Kibana

Откройте `http://192.168.56.10:5601` (первый запуск ~1 мин).

1. **Management → Stack Management → Data views → Create data view**: имя `catalog`, Index pattern `catalog-logs-*`, Timestamp field `@timestamp`.
2. **Analytics → Discover**: выберите `catalog`. Добавьте колонки `level`, `http.path`, `http.status`, `http.duration_ms`.
3. Поиск на языке KQL:
    - `http.status >= 500`
    - `level : "ERROR" and env : "lab4"`
    - `http.duration_ms > 100`
    - `tags : "server_error"`
4. Сгенерируйте ошибки (`FAIL_RATE=0.5 docker compose -f ../monitoring/compose.yaml up -d catalog` + нагрузка) и найдите их в Discover. Сопоставьте время всплеска ошибок в Kibana и на графике Grafana.
5. **Analytics → Visualize Library → Create → Lens**: график количества событий по `http.status` во времени. Сохраните на новый дашборд Kibana.

### 6.3. Запросы к Elasticsearch напрямую

```bash
curl -s 'localhost:9200/catalog-logs-*/_count?q=level:ERROR' | jq .count
curl -s -H 'Content-Type: application/json' 'localhost:9200/catalog-logs-*/_search' -d '{
  "size": 0,
  "aggs": { "by_status": { "terms": { "field": "http.status" } },
            "p95": { "percentiles": { "field": "http.duration_ms", "percents": [95] } } }
}' | jq '.aggregations'
```

!!! warning "Учебная конфигурация"
    Безопасность Elasticsearch (пароли, TLS) отключена, чтобы сосредоточиться на конвейере данных. В рабочей среде её включают обязательно, а Elasticsearch не публикуют наружу (здесь он слушает только `127.0.0.1:9200`).

!!! success "Проверка задания 6"
    В Kibana по запросу `http.status >= 500` находятся события с `level: ERROR`; `_count?q=level:ERROR` больше нуля.

---

## Задание 7. Очистка

```bash
docker compose -f ~/advanced/lab4/monitoring/compose.yaml up -d catalog    # без FAIL_RATE
cd ~/advanced/lab4/elk && docker compose stop
cd ~/advanced/lab4/monitoring && docker compose stop
free -h
```

`docker compose down -v` удаляет и тома с данными (история метрик, индексы Elasticsearch, дашборды Grafana, созданные вручную).

## Дополнительные задания

1. Blackbox-мониторинг: добавьте `prom/blackbox-exporter` и проверку `http_2xx` для адресов staging и production из ЛР 3 (`probe_success`, `probe_duration_seconds`).
2. Доставка оповещений в Telegram: получатель `telegram_configs` в Alertmanager (нужен бот и chat_id).
3. Журналы с узлов: установите Filebeat на `node1` ролью Ansible и отправляйте `/var/log/nginx/*.log` в Logstash (порт 5044 нужно опубликовать в compose).
4. Grafana Alerting: создайте оповещение в Grafana по запросу `job:app_latency:p95_5m > 0.3` и сравните с правилами Prometheus.
5. Замените ELK на Grafana Loki + Promtail/Alloy и сравните: где проще поиск, где дешевле хранение?

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| Цель `DOWN`, `connection refused` | Сервис не запущен или слушает другой порт: `curl <адрес>/metrics` с рабочей VM |
| Цель `DOWN`, `context deadline exceeded` | Нет сетевого доступа: узел выключен (`Get-VM devops-*` на сервере) или мешает файрвол узла |
| Elasticsearch перезапускается, `max virtual memory areas vm.max_map_count [65530] is too low` | `sudo sysctl -w vm.max_map_count=262144` (на стенде задано в `/etc/sysctl.d`) |
| Kibana: `Kibana server is not ready yet` | Ждите 1-2 минуты; `docker compose logs kibana` |
| В Kibana нет событий | Нет метки `logging=elk` у контейнера; `docker compose logs filebeat logstash`; проверьте диапазон времени в Discover |
| Оповещение долго в `pending` | Так и задумано: условие должно держаться `for: 2m`, а `rate[5m]` набирает данные несколько минут |
| Grafana: `No data` | Неверный диапазон времени или источник; проверьте запрос во вкладке Query Prometheus |
