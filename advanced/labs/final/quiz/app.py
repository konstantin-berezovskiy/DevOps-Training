"""Итоговый тест курса DevOps: 30 вопросов, один ответ из четырёх, результаты в PostgreSQL, отчёт в PDF.

Переменные окружения:
  DATABASE_URL     подключение к PostgreSQL
  ADMIN_PASSWORD   пароль страницы преподавателя /admin (пользователь teacher)
  TIME_LIMIT_MIN   время на тест, минут (45)      PASS_PERCENT  проходной балл, % (70)
  SHOW_ANSWERS     1 — показывать слушателю верные ответы после теста (0)
"""
import base64
import csv
import gzip
import hmac
import io
import json
import os
import random
import uuid
from datetime import UTC, datetime, timedelta, timezone
from functools import wraps
from pathlib import Path

import report
from flask import Flask, Response, abort, jsonify, redirect, render_template, request, url_for
from prometheus_client import CONTENT_TYPE_LATEST, Counter, generate_latest
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from psycopg_pool import ConnectionPool

LIMIT = int(os.getenv("TIME_LIMIT_MIN", "45"))
PASS = int(os.getenv("PASS_PERCENT", "70"))
SHOW = os.getenv("SHOW_ANSWERS", "0") == "1"
ADMIN_PASSWORD = os.getenv("ADMIN_PASSWORD", "")
MSK = timezone(timedelta(hours=3))

QUESTIONS = {q["id"]: q for q in json.loads(gzip.decompress(base64.b64decode(
    (Path(__file__).parent / "questions.dat").read_text())))}

STARTED = Counter("quiz_attempts_started_total", "Начато попыток")
FINISHED = Counter("quiz_attempts_finished_total", "Завершено попыток", ["passed"])

pool = ConnectionPool(os.getenv("DATABASE_URL", "postgresql://quiz:quiz@localhost:5432/quiz"),
                      min_size=1, max_size=4, open=False, kwargs={"row_factory": dict_row})
pool.open(wait=True, timeout=60)
with pool.connection() as c:
    c.execute("SELECT pg_advisory_xact_lock(43)")
    # plan: порядок вопросов и вариантов этой попытки; answers: {номер вопроса: выбранный вариант}
    c.execute("""CREATE TABLE IF NOT EXISTS attempts (
        id uuid PRIMARY KEY, name text NOT NULL, team text NOT NULL,
        plan jsonb NOT NULL, answers jsonb NOT NULL DEFAULT '{}',
        started_at timestamptz NOT NULL DEFAULT now(), finished_at timestamptz, score integer)""")

app = Flask(__name__)


def load(attempt_id):
    with pool.connection() as conn:
        a = conn.execute("SELECT * FROM attempts WHERE id = %s", (attempt_id,)).fetchone()
    if not a:
        abort(404)
    a["deadline"] = a["started_at"] + timedelta(minutes=LIMIT)
    # Время вышло, а кнопку не нажали: засчитать сохранённые ответы
    if not a["finished_at"] and datetime.now(UTC) > a["deadline"] + timedelta(seconds=30):
        finish(a)
        return load(attempt_id)
    return a


def finish(a):
    # Вариант 0 в банке — верный; в попытке варианты перемешаны, но хранится исходный номер варианта
    score = sum(1 for v in a["answers"].values() if v == 0)
    with pool.connection() as conn:
        done = conn.execute("UPDATE attempts SET finished_at = LEAST(now(), %s), score = %s "
                            "WHERE id = %s AND finished_at IS NULL", (a["deadline"], score, a["id"])).rowcount
    if done:
        FINISHED.labels(str(is_passed(score)).lower()).inc()


def is_passed(score):
    return score * 100 >= PASS * len(QUESTIONS)


def result(a):
    """Данные для страницы результата и PDF."""
    rows, topics = [], {q["topic"]: [0, 0] for q in QUESTIONS.values()}   # темы в порядке курса
    for n, step in enumerate(a["plan"], 1):
        q = QUESTIONS[step["q"]]
        choice = a["answers"].get(str(q["id"]))
        ok = choice == 0
        t = topics[q["topic"]]
        t[0] += ok
        t[1] += 1
        rows.append({"n": n, "topic": q["topic"], "text": q["text"], "ok": ok,
                     "answer": q["options"][choice] if choice is not None else "нет ответа",
                     "right": q["options"][0], "why": q["why"]})
    total = len(rows)
    return {"id": str(a["id"]), "name": a["name"], "team": a["team"], "score": a["score"], "total": total,
            "percent": round(a["score"] * 100 / total), "passed": is_passed(a["score"]), "pass_percent": PASS,
            "date": a["finished_at"].astimezone(MSK).strftime("%d.%m.%Y %H:%M"),
            "minutes": max(1, round((a["finished_at"] - a["started_at"]).total_seconds() / 60)),
            "topics": topics, "rows": rows}


def pdf(a, with_answers):
    if not a["finished_at"]:
        abort(409, "Тест ещё не завершён")
    return Response(report.build(result(a), with_answers), mimetype="application/pdf",
                    headers={"Content-Disposition": f'attachment; filename="devops-test-{str(a["id"])[:8]}.pdf"'})


def teacher(view):
    @wraps(view)
    def inner(*args, **kwargs):
        auth = request.authorization
        if not ADMIN_PASSWORD or not auth or auth.username != "teacher" \
                or not hmac.compare_digest((auth.password or "").encode(), ADMIN_PASSWORD.encode()):
            return Response("Нужен вход преподавателя", 401, {"WWW-Authenticate": 'Basic realm="quiz"'})
        return view(*args, **kwargs)
    return inner


@app.get("/")
def index():
    return render_template("index.html", total=len(QUESTIONS), limit=LIMIT, pass_percent=PASS)


@app.post("/start")
def start():
    name, team = (request.form.get(k, "").strip()[:100] for k in ("name", "team"))
    if len(name) < 3:
        return render_template("index.html", total=len(QUESTIONS), limit=LIMIT, pass_percent=PASS,
                               error="Укажите фамилию и имя"), 400
    plan = [{"q": i, "o": random.sample(range(4), 4)} for i in random.sample(sorted(QUESTIONS), len(QUESTIONS))]
    attempt_id = uuid.uuid4()
    with pool.connection() as conn:
        conn.execute("INSERT INTO attempts (id, name, team, plan) VALUES (%s, %s, %s, %s)",
                     (attempt_id, name, team, Jsonb(plan)))
    STARTED.inc()
    return redirect(url_for("attempt", attempt_id=attempt_id), 303)


@app.get("/attempt/<uuid:attempt_id>")
def attempt(attempt_id):
    a = load(attempt_id)
    if a["finished_at"]:
        return redirect(url_for("show_result", attempt_id=attempt_id))
    # Наружу уходит положение варианта в перемешанном списке, а не его номер в банке
    questions = [{"n": n, "q": s["q"], "text": QUESTIONS[s["q"]]["text"], "topic": QUESTIONS[s["q"]]["topic"],
                  "options": [QUESTIONS[s["q"]]["options"][o] for o in s["o"]],
                  "chosen": s["o"].index(a["answers"][str(s["q"])]) if str(s["q"]) in a["answers"] else None}
                 for n, s in enumerate(a["plan"], 1)]
    left = max(0, int((a["deadline"] - datetime.now(UTC)).total_seconds()))
    return render_template("attempt.html", a=a, questions=questions, left=left)


@app.post("/attempt/<uuid:attempt_id>/answer")
def answer(attempt_id):
    """Сохраняет ответ сразу, поэтому перезагрузка страницы или пода не теряет работу."""
    a = load(attempt_id)
    data = request.get_json(silent=True) or {}
    step = next((s for s in a["plan"] if s["q"] == data.get("q")), None)
    if a["finished_at"]:
        return jsonify(error="тест завершён"), 409
    if not step or data.get("o") not in (0, 1, 2, 3):
        return jsonify(error="неверный запрос"), 400
    with pool.connection() as conn:
        conn.execute("UPDATE attempts SET answers = answers || %s WHERE id = %s AND finished_at IS NULL",
                     (Jsonb({str(step["q"]): step["o"][data["o"]]}), attempt_id))
    return jsonify(saved=True)


@app.post("/attempt/<uuid:attempt_id>/finish")
def finish_attempt(attempt_id):
    a = load(attempt_id)
    if not a["finished_at"]:
        finish(a)
    return redirect(url_for("show_result", attempt_id=attempt_id), 303)


@app.get("/result/<uuid:attempt_id>")
def show_result(attempt_id):
    a = load(attempt_id)
    if not a["finished_at"]:
        return redirect(url_for("attempt", attempt_id=attempt_id))
    return render_template("result.html", r=result(a), show=SHOW)


@app.get("/result/<uuid:attempt_id>.pdf")
def result_pdf(attempt_id):
    return pdf(load(attempt_id), SHOW)


@app.get("/admin")
@teacher
def admin():
    with pool.connection() as conn:
        rows = conn.execute("SELECT * FROM attempts ORDER BY started_at DESC").fetchall()
    return render_template("admin.html", rows=rows, total=len(QUESTIONS), is_passed=is_passed, tz=MSK)


@app.get("/admin/<uuid:attempt_id>.pdf")
@teacher
def admin_pdf(attempt_id):
    return pdf(load(attempt_id), True)


@app.get("/admin/results.csv")
@teacher
def admin_csv():
    with pool.connection() as conn:
        rows = conn.execute("SELECT * FROM attempts WHERE finished_at IS NOT NULL ORDER BY finished_at").fetchall()
    out = io.StringIO()
    w = csv.writer(out, delimiter=";")
    w.writerow(["Слушатель", "Группа", "Баллы", "Из", "Зачёт", "Завершён"])
    for r in rows:
        # апостроф не даёт Excel выполнить имя, начинающееся с =, +, - или @, как формулу
        cells = ["'" + v if v[:1] in ("=", "+", "-", "@") else v for v in (r["name"], r["team"])]
        w.writerow([*cells, r["score"], len(QUESTIONS), "да" if is_passed(r["score"]) else "нет",
                    r["finished_at"].astimezone(MSK).strftime("%d.%m.%Y %H:%M")])
    return Response("\ufeff" + out.getvalue(), mimetype="text/csv",
                    headers={"Content-Disposition": 'attachment; filename="results.csv"'})


@app.get("/health")
def health():
    return {"status": "ok", "questions": len(QUESTIONS)}


@app.get("/ready")
def ready():
    try:
        with pool.connection(timeout=2) as conn:
            conn.execute("SELECT 1")
    except Exception as e:  # база недоступна — под не готов
        return jsonify(status="not ready", error=type(e).__name__), 503
    return {"status": "ready"}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)
