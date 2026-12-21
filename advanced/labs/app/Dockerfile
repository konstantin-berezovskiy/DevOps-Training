# Образ приложения «Каталог». Сборка: docker build -t catalog:1.0 .
FROM python:3.12-slim

WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

ARG APP_VERSION=1.0
ENV APP_VERSION=${APP_VERSION} PORT=8000
EXPOSE 8000
# nobody: числовой UID нужен для проверки runAsNonRoot в Kubernetes
USER 65534:65534

HEALTHCHECK --interval=15s --timeout=3s CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"
# Один процесс с потоками: метрики prometheus_client хранятся в памяти процесса
CMD ["gunicorn", "-b", "0.0.0.0:8000", "-w", "1", "--threads", "4", "app:app"]
