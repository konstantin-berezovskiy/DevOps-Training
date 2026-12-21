#!/bin/sh
# Выполняется на целевом узле через ssh (см. .deploy в .gitlab-ci.yml).
# Переменные: IMAGE, APP_ENV, REGISTRY, REG_USER, REG_PASSWORD
set -eu
echo "$REG_PASSWORD" | docker login -u "$REG_USER" --password-stdin "$REGISTRY" >/dev/null
docker pull -q "$IMAGE"
docker rm -f catalog >/dev/null 2>&1 || true
docker run -d --name catalog --restart unless-stopped -p 8000:8000 \
  -e APP_ENV="$APP_ENV" --log-opt max-size=10m "$IMAGE"
docker logout "$REGISTRY" >/dev/null
docker ps --filter name=catalog --format '{{.Names}} {{.Image}} {{.Status}}'
