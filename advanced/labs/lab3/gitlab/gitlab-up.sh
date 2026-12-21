#!/usr/bin/env bash
# Запуск GitLab на рабочей VM. Первый запуск 4-6 минут.
#   ./gitlab-up.sh            запустить и дождаться готовности
#   ./gitlab-up.sh register <токен glrt-...>   зарегистрировать раннер (задание 2)
# Остановка без потери данных: docker compose stop (в этой папке); удаление всего: docker compose down -v
set -euo pipefail
cd "$(dirname "$0")"
PRIVATE_IP=$(hostname -I | awk '{print $1}')
# Внешний IP стенда задаёт стенд (STAND_PUBLIC_IP в /etc/profile.d/devops-lab-env.sh)
[ -r /etc/profile.d/devops-lab-env.sh ] && . /etc/profile.d/devops-lab-env.sh
PUBLIC_IP=${STAND_PUBLIC_IP:-$(curl -s -m 3 -H Metadata:true \
  "http://169.254.169.254/metadata/instance/network/interface/0/ipv4/ipAddress/0/publicIpAddress?api-version=2021-02-01&format=text" || true)}
PUBLIC_IP=${PUBLIC_IP:-$PRIVATE_IP}
PW_FILE="$HOME/.gitlab-root-password"
[ -s "$PW_FILE" ] || { (umask 077; echo "Lab-$(openssl rand -hex 6)" > "$PW_FILE"); }
# .env читает docker compose: дальше можно запускать docker compose stop/start/logs без скрипта
printf 'PUBLIC_IP=%s\nPRIVATE_IP=%s\nGITLAB_ROOT_PASSWORD=%s\n' "$PUBLIC_IP" "$PRIVATE_IP" "$(cat "$PW_FILE")" > .env
chmod 600 .env

if [ "${1:-}" = register ]; then
  [ -n "${2:-}" ] || { echo "Укажите токен раннера: $0 register glrt-..."; exit 1; }
  docker exec gitlab-runner gitlab-runner register --non-interactive \
    --url "http://${PRIVATE_IP}:8929" --clone-url "http://${PRIVATE_IP}:8929" --token "$2" \
    --executor docker --docker-image alpine:3.22 --docker-pull-policy if-not-present \
    --docker-volumes /var/run/docker.sock:/var/run/docker.sock --description "$(hostname)-docker"
  docker exec gitlab-runner sed -i 's/^concurrent = .*/concurrent = 2/' /etc/gitlab-runner/config.toml
  docker exec gitlab-runner gitlab-runner list
  exit 0
fi

docker compose up -d
echo "Ждём готовности GitLab (первый запуск 4-6 минут)..."
for i in $(seq 1 60); do
  [ "$(docker inspect -f '{{.State.Health.Status}}' gitlab 2>/dev/null)" = healthy ] && break
  sleep 10; printf '.'
done
echo
docker compose ps
cat <<INFO

GitLab:  http://${PUBLIC_IP}:8929      (с рабочей VM: http://${PRIVATE_IP}:8929)
Вход:    root / $(cat "$PW_FILE")      (пароль хранится в $PW_FILE)
Реестр:  ${PRIVATE_IP}:5050
INFO
