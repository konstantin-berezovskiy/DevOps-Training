"""Общее для API и обработчика: PostgreSQL (товары и заказы) и очередь заказов в Redis."""
import os

import redis
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://shop:shop@localhost:5432/shop")
REDIS_URL = os.getenv("REDIS_URL", "redis://localhost:6379/0")
QUEUE = "orders"

pool = ConnectionPool(DATABASE_URL, min_size=1, max_size=4, open=False, kwargs={"row_factory": dict_row})
queue = redis.Redis.from_url(REDIS_URL, socket_connect_timeout=3, decode_responses=True)

SCHEMA = """
CREATE TABLE IF NOT EXISTS items (id serial PRIMARY KEY, name text NOT NULL UNIQUE, price integer NOT NULL CHECK (price >= 0));
CREATE TABLE IF NOT EXISTS orders (
    id serial PRIMARY KEY,
    item_id integer NOT NULL REFERENCES items(id),
    qty integer NOT NULL CHECK (qty > 0),
    status text NOT NULL DEFAULT 'new',
    created_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz);
INSERT INTO items (name, price) VALUES ('Ноутбук', 89990), ('Монитор 27"', 32990), ('Клавиатура', 4990)
ON CONFLICT (name) DO NOTHING;
"""


def init():
    """Ждёт базу и создаёт таблицы. Блокировка нужна, чтобы реплики не делали это одновременно."""
    pool.open(wait=True, timeout=60)
    with pool.connection() as conn:
        conn.execute("SELECT pg_advisory_xact_lock(42)")
        conn.execute(SCHEMA)
