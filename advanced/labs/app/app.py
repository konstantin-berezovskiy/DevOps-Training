"""Учебное приложение углублённого курса «Каталог»: REST API, метрики Prometheus, журналы JSON.

Сквозной пример курса: ЛР 1 (Git), ЛР 3 (CI/CD), ЛР 4 (мониторинг и журналы), ЛР 5 (Kubernetes).
Переменные окружения:
  APP_VERSION   версия, показывается на главной странице и в /health   (по умолчанию 1.0)
  APP_COLOR     цвет фона главной страницы                              (blue)
  APP_ENV       имя окружения: dev, staging, prod                       (dev)
  FAIL_RATE     доля запросов /api/items, завершающихся ошибкой 500 (0..1), для демонстрации алертов
  SLOW_MS       искусственная задержка ответа /api/items, мс
"""
import json
import logging
import os
import random
import socket
import sys
import time

from flask import Flask, Response, g, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Gauge, Histogram, generate_latest

VERSION = os.getenv("APP_VERSION", "1.0")
COLOR = os.getenv("APP_COLOR", "blue")
ENV = os.getenv("APP_ENV", "dev")
FAIL_RATE = float(os.getenv("FAIL_RATE", "0"))
SLOW_MS = int(os.getenv("SLOW_MS", "0"))
HOST = socket.gethostname()

ITEMS = [
    {"id": 1, "name": "Ноутбук", "price": 89990},
    {"id": 2, "name": "Монитор 27\"", "price": 32990},
    {"id": 3, "name": "Клавиатура", "price": 4990},
]

# --- Метрики Prometheus --------------------------------------------------------
REQUESTS = Counter("app_requests_total", "Число HTTP-запросов", ["method", "endpoint", "status"])
LATENCY = Histogram("app_request_duration_seconds", "Длительность обработки запроса", ["endpoint"],
                    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5))
ITEMS_GAUGE = Gauge("app_items", "Число товаров в каталоге")
INFO = Gauge("app_info", "Версия приложения", ["version", "env"])
INFO.labels(VERSION, ENV).set(1)


# --- Журнал в формате JSON (одна строка — одно событие): удобно для ELK -------------
class JsonFormatter(logging.Formatter):
    def format(self, record):
        event = {"@timestamp": time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(record.created)) + "Z",
                 "level": record.levelname, "logger": record.name, "message": record.getMessage(),
                 "service": "catalog", "version": VERSION, "env": ENV, "hostname": HOST}
        event.update(getattr(record, "extra_fields", {}))
        return json.dumps(event, ensure_ascii=False)


handler = logging.StreamHandler(sys.stdout)
handler.setFormatter(JsonFormatter())
log = logging.getLogger("catalog")
log.addHandler(handler)
log.setLevel(logging.INFO)
logging.getLogger("werkzeug").disabled = True

app = Flask(__name__)
app.json.ensure_ascii = False


@app.before_request
def start_timer():
    g.start = time.perf_counter()


@app.after_request
def record(resp):
    endpoint = request.url_rule.rule if request.url_rule else "unknown"
    if endpoint != "/metrics":
        elapsed = time.perf_counter() - g.start
        REQUESTS.labels(request.method, endpoint, resp.status_code).inc()
        LATENCY.labels(endpoint).observe(elapsed)
        log.info("%s %s %s", request.method, request.path, resp.status_code, extra={"extra_fields": {
            "http": {"method": request.method, "path": request.path, "status": resp.status_code,
                     "duration_ms": round(elapsed * 1000, 1)},
            "client": request.headers.get("X-Forwarded-For", request.remote_addr)}})
    return resp


@app.route("/")
def index():
    return (f"<body style='font-family:sans-serif;background:{COLOR};color:white;padding:2em'>"
            f"<h1>Каталог</h1><p>Версия <b>{VERSION}</b>, окружение <b>{ENV}</b></p>"
            f"<p>Хост: <b>{HOST}</b></p><p>Товаров: <b>{len(ITEMS)}</b> — "
            f"<a style='color:white' href='/api/items'>/api/items</a></p></body>")


@app.route("/health")
def health():
    return {"status": "ok", "version": VERSION, "env": ENV, "host": HOST}


@app.route("/api/items")
def list_items():
    if SLOW_MS:
        time.sleep(SLOW_MS / 1000 * random.uniform(0.5, 1.5))
    if FAIL_RATE and random.random() < FAIL_RATE:
        log.error("Сбой при чтении каталога", extra={"extra_fields": {"error": "simulated"}})
        return jsonify(error="internal error"), 500
    return jsonify(ITEMS)


@app.route("/api/items/<int:item_id>")
def get_item(item_id):
    for item in ITEMS:
        if item["id"] == item_id:
            return jsonify(item)
    return jsonify(error="not found"), 404


@app.route("/api/items", methods=["POST"])
def add_item():
    data = request.get_json(silent=True) or {}
    if not data.get("name") or not isinstance(data.get("price"), int) or data["price"] < 0:
        return jsonify(error="нужны поля name (строка) и price (целое >= 0)"), 400
    item = {"id": max(i["id"] for i in ITEMS) + 1, "name": data["name"], "price": data["price"]}
    ITEMS.append(item)
    ITEMS_GAUGE.set(len(ITEMS))
    return jsonify(item), 201


@app.route("/metrics")
def metrics():
    ITEMS_GAUGE.set(len(ITEMS))
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "8000")))
