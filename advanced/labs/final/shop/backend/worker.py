"""Обработчик заказов: берёт номера из очереди Redis и отмечает заказы выполненными. Метрики — на :8000/metrics."""
import os
import signal
import time

from prometheus_client import Counter, Gauge, Histogram, start_http_server

import db

WORK_MS = int(os.getenv("WORK_MS", "200"))      # сколько «выполняется» один заказ
PROCESSED = Counter("shop_orders_processed_total", "Число обработанных заказов")
DURATION = Histogram("shop_order_duration_seconds", "Длительность обработки заказа")
QUEUE_LEN = Gauge("shop_queue_length", "Заказов в очереди")
running = True


def stop(*_):
    global running
    running = False                              # закончить текущий заказ и выйти: корректная остановка пода


def process(order_id):
    with DURATION.time():
        time.sleep(WORK_MS / 1000)
        with db.pool.connection() as conn:
            conn.execute("UPDATE orders SET status = 'done', processed_at = now() WHERE id = %s", (order_id,))
    PROCESSED.inc()


def main():
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    db.init()
    start_http_server(8000)
    print("worker запущен", flush=True)
    while running:
        try:
            QUEUE_LEN.set(db.queue.llen(db.QUEUE))
            got = db.queue.blpop([db.QUEUE], timeout=2)
        except db.redis.RedisError as e:
            print(f"очередь недоступна: {type(e).__name__}", flush=True)
            time.sleep(2)
            continue
        if not got:
            continue
        try:
            process(int(got[1]))
        except Exception as e:                   # заказ не потерян: вернуть в очередь
            print(f"заказ {got[1]} не обработан: {type(e).__name__}", flush=True)
            db.queue.lpush(db.QUEUE, got[1])
            time.sleep(2)


if __name__ == "__main__":
    main()
