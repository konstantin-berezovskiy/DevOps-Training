# Итоговый тест.  docker build -t quiz:1.0 .      Тесты: docker build --target test -t quiz:test .
FROM python:3.12-slim AS base
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
# Шрифт с кириллицей для PDF
RUN apt-get update && apt-get install -y --no-install-recommends fonts-dejavu-core && rm -rf /var/lib/apt/lists/*
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py report.py questions.dat ./
COPY templates templates

FROM base AS test
RUN pip install --no-cache-dir pytest==8.*
COPY tests tests
CMD ["python", "-m", "pytest", "-q", "-p", "no:cacheprovider"]

FROM base
EXPOSE 8000
USER 65534:65534
CMD ["gunicorn", "-b", "0.0.0.0:8000", "-w", "1", "--threads", "8", "app:app"]
