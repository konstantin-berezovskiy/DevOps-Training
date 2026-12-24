"""Тесты с настоящими PostgreSQL и Redis: в конвейере их поднимает секция services, локально — compose."""
import pytest

import db
import worker
from app import app


@pytest.fixture()
def client():
    db.queue.delete(db.QUEUE)
    return app.test_client()


def test_health_and_ready(client):
    assert client.get("/health").get_json()["status"] == "ok"
    assert client.get("/ready").status_code == 200


def test_items(client):
    r = client.get("/api/items")
    assert r.status_code == 200 and len(r.get_json()) >= 3


def test_order_is_queued_and_processed(client):
    r = client.post("/api/orders", json={"item_id": 1, "qty": 2})
    assert r.status_code == 201
    order_id = r.get_json()["id"]
    assert db.queue.lrange(db.QUEUE, 0, -1) == [str(order_id)]
    worker.process(order_id)
    done = next(o for o in client.get("/api/orders").get_json() if o["id"] == order_id)
    assert done["status"] == "done"


@pytest.mark.parametrize("body,code", [({}, 400), ({"item_id": 1, "qty": 0}, 400), ({"item_id": 9999}, 404)])
def test_bad_order(client, body, code):
    assert client.post("/api/orders", json=body).status_code == code


def test_metrics(client):
    client.get("/api/items")
    assert b'app_requests_total{endpoint="/api/items"' in client.get("/metrics").data
