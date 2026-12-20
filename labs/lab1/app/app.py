"""Учебное веб-приложение ЛР 1: показывает имя хоста, цвет и счётчик посещений.
Если задана переменная REDIS_HOST, счётчик хранится в Redis, иначе — в памяти процесса."""
import os
import socket

from flask import Flask

app = Flask(__name__)
COLOR = os.getenv("APP_COLOR", "blue")
VERSION = os.getenv("APP_VERSION", "1.0")
REDIS_HOST = os.getenv("REDIS_HOST")
_local_hits = 0

if REDIS_HOST:
    import redis
    store = redis.Redis(host=REDIS_HOST, port=6379, socket_connect_timeout=2)


def hit() -> str:
    global _local_hits
    if REDIS_HOST:
        try:
            return str(store.incr("hits"))
        except redis.exceptions.ConnectionError:
            return "нет связи с Redis"
    _local_hits += 1
    return str(_local_hits)


@app.route("/")
def index():
    return (
        f"<body style='font-family:sans-serif;background:{COLOR};color:white;padding:2em'>"
        f"<h1>Привет из контейнера!</h1>"
        f"<p>Хост (ID контейнера): <b>{socket.gethostname()}</b></p>"
        f"<p>Версия: <b>{VERSION}</b>, цвет: <b>{COLOR}</b></p>"
        f"<p>Посещений: <b>{hit()}</b></p></body>"
    )


@app.route("/health")
def health():
    return {"status": "ok", "version": VERSION}


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
