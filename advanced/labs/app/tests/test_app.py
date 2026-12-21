"""Модульные тесты «Каталога». Запуск: pytest -q"""
import pytest

from app import app


@pytest.fixture
def client():
    app.config["TESTING"] = True
    with app.test_client() as c:
        yield c


def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.get_json()["status"] == "ok"


def test_items_list(client):
    r = client.get("/api/items")
    assert r.status_code == 200
    assert len(r.get_json()) >= 3


def test_item_not_found(client):
    assert client.get("/api/items/999").status_code == 404


def test_add_item_validation(client):
    assert client.post("/api/items", json={"name": "Мышь"}).status_code == 400
    r = client.post("/api/items", json={"name": "Мышь", "price": 990})
    assert r.status_code == 201 and r.get_json()["name"] == "Мышь"


def test_metrics(client):
    client.get("/health")
    body = client.get("/metrics").get_data(as_text=True)
    assert "app_requests_total" in body
