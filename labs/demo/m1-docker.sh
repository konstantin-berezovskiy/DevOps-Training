#!/usr/bin/env bash
# Демонстрация модуля 1 «Docker» (по ЛР 1). Нужны: Docker, образы nginx:alpine;
# для шага 5 — исходники EshopOnWebDN11 (клонируются автоматически, сборка 3–5 минут).
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 1. Docker"
STEPS=("Контейнеры: запуск, журнал, exec, жизненный цикл"
       "Ограничения ресурсов и переменные окружения"
       "Dockerfile: сборка образа, слои и кэш"
       "Сети и тома: приложение + Redis"
       "eShopOnWeb: многоэтапная сборка и Compose"
       "Очистка")

step1() {
  run docker run hello-world
  run docker ps -a --filter ancestor=hello-world
  say "Веб-сервер в фоне, порт 8080 хоста → 80 контейнера"
  run docker run -d --name web -p 8080:80 nginx:alpine
  run 'curl -s localhost:8080 | head -5'
  browser 8080
  run docker logs --tail 5 web
  run 'docker exec web sh -c "hostname; ps"'
  run docker top web
  run "docker inspect -f '{{.State.Pid}} {{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' web"
  run docker stats --no-stream web
  say "Жизненный цикл: stop → start → rm"
  run 'docker stop web && docker ps -a --filter name=web'
  run 'docker start web && docker ps --filter name=web'
  run docker rm web
  run docker rm -f web
  say "PID 1: контейнер живёт, пока работает главный процесс"
  run docker run -d --name u2 ubuntu:24.04
  run docker ps -a --filter name=u2
}

step2() {
  run docker run -d --name limited --memory 64m --cpus 0.5 -e GREETING=привет nginx:alpine
  run "docker inspect -f '{{.HostConfig.Memory}} {{.HostConfig.NanoCpus}}' limited"
  run "docker exec limited sh -c 'echo \$GREETING'"
  run docker stats --no-stream limited
  run docker rm -f limited u2
}

step3() {
  workdir lab1/app
  cp -f "$COURSE_LABS/lab1/app/"* "$COURSE_LABS/lab1/solution/Dockerfile" "$COURSE_LABS/lab1/solution/.dockerignore" .
  run cat Dockerfile
  run docker build -t hello:1.0 .
  run docker images hello
  run docker run -d --name hello -p 5000:5000 hello:1.0
  run 'sleep 2; curl -s localhost:5000/health; echo'
  browser 5000
  say "Слои образа и кэш: повторная сборка почти мгновенная"
  run docker history hello:1.0
  run docker build -t hello:1.1 .
  say "Один образ — разные настройки через переменные окружения"
  run docker run -d --name hello-green -p 5001:5000 -e APP_COLOR=green -e APP_VERSION=1.1 hello:1.1
  run 'sleep 2; curl -s localhost:5001 | grep -o "Версия: <b>[^<]*"'
  run docker exec hello id
  run docker rm -f hello hello-green
}

step4() {
  run docker network create appnet
  run docker volume create redis-data
  run docker run -d --name redis --network appnet -v redis-data:/data redis:7-alpine redis-server --appendonly yes
  run 'for i in 1 2; do docker run -d --name app$i --network appnet -p 500$i:5000 -e REDIS_HOST=redis -e APP_COLOR=$([ $i = 1 ] && echo blue || echo purple) hello:1.1; done'
  run 'sleep 2; for i in 1 2 1 2; do curl -s localhost:500$i | grep -o "Посещений: <b>[^<]*"; done'
  say "Имена контейнеров резолвятся только в пользовательской сети"
  run docker run --rm busybox ping -c1 -W2 redis
  run docker run --rm --network appnet busybox ping -c1 -W2 redis
  say "Данные в томе переживают пересоздание контейнера"
  run docker rm -f redis
  run docker run -d --name redis --network appnet -v redis-data:/data redis:7-alpine redis-server --appendonly yes
  run 'sleep 2; curl -s localhost:5001 | grep -o "Посещений: <b>[^<]*"'
  say "Bind mount: папка хоста внутри контейнера"
  run 'mkdir -p site && echo "<h1>Страница с хоста</h1>" > site/index.html'
  run 'docker run -d --name static -p 8081:80 -v "$PWD/site":/usr/share/nginx/html:ro nginx:alpine'
  run 'sleep 1; curl -s localhost:8081; echo "<p>Изменено на хосте</p>" >> site/index.html; curl -s localhost:8081'
  run docker rm -f static app1 app2 redis
}

step5() {
  local src="$HOME/EshopOnWebDN11"
  [ -d "$src" ] || run git clone --depth 1 https://github.com/MicrosoftLearning/EshopOnWebDN11.git "$src"
  cd "$src" || return
  cp -f "$COURSE_LABS/lab1/eshop/compose.yaml" compose.lab.yaml
  run cat src/Web/Dockerfile
  say "Многоэтапная сборка: SDK-образ для сборки, aspnet-образ для запуска"
  run 'docker images | grep -E "eshop|dotnet/(sdk|aspnet)"'
  run cat compose.lab.yaml
  say "Если образы уже есть, сборка займёт секунды (кэш); с нуля — 3–5 минут"
  run docker compose -f compose.lab.yaml up -d --build
  run docker compose -f compose.lab.yaml ps
  run docker compose -f compose.lab.yaml exec web getent hosts api
  run 'sleep 5; curl -s -o /dev/null -w "%{http_code}\n" localhost:5106/'
  browser 5106; browser 5200 /swagger
}

step6() {
  run 'docker compose -f ~/EshopOnWebDN11/compose.lab.yaml down 2>/dev/null; docker rm -f web limited u2 hello hello-green app1 app2 redis static 2>/dev/null; true'
  run 'docker network rm appnet 2>/dev/null; docker volume rm redis-data 2>/dev/null; true'
  run docker system df
}

demo_main "$@"
