"""Нужны PostgreSQL (DATABASE_URL) и шрифты DejaVu: запускайте в контейнере, см. инструкцию."""
import os
import re

os.environ["ADMIN_PASSWORD"] = "secret"
import app as quiz  # noqa: E402

client = quiz.app.test_client()


def begin(name="Тест Тестов"):
    r = client.post("/start", data={"name": name, "team": "A"})
    assert r.status_code == 303
    return r.headers["Location"].rsplit("/", 1)[1]


def plan(attempt):
    with quiz.pool.connection() as c:
        return c.execute("SELECT plan FROM attempts WHERE id = %s", (attempt,)).fetchone()["plan"]


def test_bank():
    assert len(quiz.QUESTIONS) == 30
    assert all(len(set(q["options"])) == 4 for q in quiz.QUESTIONS.values())


def test_full_cycle():
    a = begin()
    page = client.get(f"/attempt/{a}").text
    assert len(re.findall('type="radio"', page)) == 120
    for n, s in enumerate(plan(a)):                     # 24 верных, 6 неверных
        right = s["o"].index(0)
        r = client.post(f"/attempt/{a}/answer", json={"q": s["q"], "o": right if n < 24 else (right + 1) % 4})
        assert r.status_code == 200
    assert client.get(f"/attempt/{a}").text.count(" checked") == 30
    client.post(f"/attempt/{a}/finish")
    text = client.get(f"/result/{a}").text
    assert "24 из 30 (80 %) — зачёт" in text and "Правильный ответ" not in text
    pdf = client.get(f"/result/{a}.pdf")
    assert pdf.data.startswith(b"%PDF") and pdf.mimetype == "application/pdf"
    assert client.post(f"/attempt/{a}/answer", json={"q": 1, "o": 0}).status_code == 409


def test_unfinished_pdf_and_bad_input():
    a = begin()
    assert client.get(f"/result/{a}.pdf").status_code == 409
    assert client.post(f"/attempt/{a}/answer", json={"q": 99, "o": 0}).status_code == 400
    assert client.post("/start", data={"name": ""}).status_code == 400


def test_timeout_finishes_attempt():
    a = begin()
    with quiz.pool.connection() as c:
        c.execute("UPDATE attempts SET started_at = now() - interval '3 hours' WHERE id = %s", (a,))
    assert client.get(f"/attempt/{a}").status_code == 302
    assert "0 из 30" in client.get(f"/result/{a}").text


def test_admin():
    assert client.get("/admin").status_code == 401
    assert client.get("/admin", auth=("teacher", "wrong")).status_code == 401
    begin("=HYPERLINK")
    assert "Результаты" in client.get("/admin", auth=("teacher", "secret")).text
    assert client.get("/admin/results.csv", auth=("teacher", "secret")).status_code == 200
