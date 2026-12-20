# Эталонное решение задания 2 ЛР 1
FROM python:3.12-slim

WORKDIR /app

# Зависимости отдельным слоем: при изменении кода не переустанавливаются
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

ENV APP_COLOR=blue \
    APP_VERSION=1.0
EXPOSE 5000

# Не запускаем приложение от root
USER nobody

CMD ["python", "app.py"]
