# «Каталог» — учебное приложение углублённого курса

REST API на Flask: `/`, `/health`, `/api/items`, `/metrics` (Prometheus). Журналы — JSON в stdout.

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements-dev.txt
pytest -q && ruff check .
python app.py            # http://localhost:8000
```
