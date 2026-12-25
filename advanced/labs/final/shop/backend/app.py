"""API «Магазина»: товары, заказы, метрики Prometheus, журнал JSON.

Развитие «Каталога» из ЛР 1-5: данные хранятся в PostgreSQL, заказы уходят в очередь Redis,
их выполняет worker.py. Переменные окружения:
  DATABASE_URL, REDIS_URL         подключения
  APP_VERSION, APP_ENV, APP_COLOR версия, окружение, цвет страницы
  FAIL_RATE                       доля запросов /api/items с ошибкой 500 (0..1), для учений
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

import db

VERSION = os.getenv("APP_VERSION", "dev")
ENV = os.getenv("APP_ENV", "dev")
COLOR = os.getenv("APP_COLOR", "#1565c0")
FAIL_RATE = float(os.getenv("FAIL_RATE", "0"))
HOST = socket.gethostname()

REQUESTS = Counter("app_requests_total", "Число HTTP-запросов", ["method", "endpoint", "status"])
LATENCY = Histogram("app_request_duration_seconds", "Длительность обработки запроса", ["endpoint"],
                    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5))
ORDERS = Counter("shop_orders_created_total", "Число созданных заказов")
INFO = Gauge("app_info", "Версия приложения", ["version"])
INFO.labels(VERSION).set(1)


class JsonFormatter(logging.Formatter):
    def format(self, record):
        event = {"@timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(record.created)),
                 "level": record.levelname, "message": record.getMessage(),
                 "service": "shop-api", "version": VERSION, "env": ENV, "hostname": HOST}
        event.update(getattr(record, "fields", {}))
        return json.dumps(event, ensure_ascii=False)


handler = logging.StreamHandler(sys.stdout)
handler.setFormatter(JsonFormatter())
log = logging.getLogger("shop")
log.addHandler(handler)
log.setLevel(logging.INFO)

app = Flask(__name__)
app.json.ensure_ascii = False
db.init()


@app.before_request
def start_timer():
    g.start = time.perf_counter()


@app.after_request
def record(resp):
    endpoint = request.url_rule.rule if request.url_rule else "unknown"
    if endpoint not in ("/metrics", "/health", "/ready"):
        elapsed = time.perf_counter() - g.start
        REQUESTS.labels(request.method, endpoint, resp.status_code).inc()
        LATENCY.labels(endpoint).observe(elapsed)
        log.info("%s %s %s", request.method, request.path, resp.status_code,
                 extra={"fields": {"status": resp.status_code, "duration_ms": round(elapsed * 1000, 1)}})
    return resp


@app.route("/health")
def health():
    """Процесс жив (livenessProbe). Базу не проверяет: её сбой не лечится перезапуском API."""
    return {"status": "ok", "version": VERSION, "env": ENV, "color": COLOR, "host": HOST}


@app.route("/ready")
def ready():
    """Готов принимать запросы (readinessProbe): отвечают PostgreSQL и Redis."""
    try:
        with db.pool.connection(timeout=2) as conn:
            conn.execute("SELECT 1")
        db.queue.ping()
    except Exception as e:  # любая ошибка зависимостей означает «не готов»
        return jsonify(status="not ready", error=type(e).__name__), 503
    return {"status": "ready"}


@app.route("/api/items")
def items():
    if FAIL_RATE and random.random() < FAIL_RATE:
        log.error("Сбой при чтении товаров", extra={"fields": {"error": "simulated"}})
        return jsonify(error="internal error"), 500
    with db.pool.connection() as conn:
        return jsonify(conn.execute("SELECT id, name, price FROM items ORDER BY id").fetchall())


@app.route("/api/orders", methods=["GET"])
def list_orders():
    with db.pool.connection() as conn:
        rows = conn.execute("SELECT o.id, i.name AS item, o.qty, o.qty * i.price AS total, o.status "
                            "FROM orders o JOIN items i ON i.id = o.item_id ORDER BY o.id DESC LIMIT 20").fetchall()
    return jsonify(rows)


@app.route("/api/orders", methods=["POST"])
def create_order():
    data = request.get_json(silent=True) or {}
    item_id, qty = data.get("item_id"), data.get("qty", 1)
    if type(item_id) is not int or type(qty) is not int or not 1 <= qty <= 100:
        return jsonify(error="нужны item_id (целое) и qty (1..100)"), 400
    with db.pool.connection() as conn:
        if not conn.execute("SELECT 1 FROM items WHERE id = %s", (item_id,)).fetchone():
            return jsonify(error="товар не найден"), 404
        order = conn.execute("INSERT INTO orders (item_id, qty) VALUES (%s, %s) RETURNING id, status",
                             (item_id, qty)).fetchone()
    db.queue.rpush(db.QUEUE, order["id"])
    ORDERS.inc()
    return jsonify(order), 201


@app.route("/metrics")
def metrics():
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)
