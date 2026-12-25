#!/usr/bin/env bash
# Дополнение стенда для курса «DevOps для инженеров. Углублённый уровень».
# Ставится поверх install-workstation.sh (базовый уровень) на рабочую VM; повторный запуск безопасен.
#   sudo bash install-advanced.sh [<пользователь>]
# Локальный стенд Hyper-V: sudo REGISTRY=192.168.56.10:5050 bash install-advanced.sh (это делает hyperv/sync-local.ps1 -Tools)
# Что добавляет:
#   - Helm 4, Kustomize, istioctl (Istio с примерами в /opt/istio);
#   - Docker: доверие к реестру GitLab по HTTP (10.10.1.10:5050), vm.max_map_count для Elasticsearch;
#   - предзагрузку образов GitLab, Prometheus/Grafana, Elastic (экономит 10-15 мин на занятии);
#   - Docker на node1/node2 (цели развёртывания ЛР 3) через Ansible.
set -euo pipefail

STUDENT_USER="${1:-${SUDO_USER:-student}}"
STUDENT_HOME="$(getent passwd "${STUDENT_USER}" | cut -d: -f6)"
ARCH="$(dpkg --print-architecture)"
export DEBIAN_FRONTEND=noninteractive
log() { echo -e "\n=== $* ==="; }

# Версии (проверены 21.12.2026). Меняются здесь и в advanced/labs/*/.env
ISTIO_VERSION="${ISTIO_VERSION:-1.32.2}"
KUSTOMIZE_VERSION="${KUSTOMIZE_VERSION:-5.8.3}"
REGISTRY="${REGISTRY:-10.10.1.10:5050}"
IMAGES=(
  gitlab/gitlab-ce:19.7.0-ce.0 gitlab/gitlab-runner:alpine-v19.7.0 docker:29-cli alpine:3.22
  prom/prometheus:v3.17.0 prom/alertmanager:v0.35.1 prom/node-exporter:v1.13.1 grafana/grafana:13.4.0
  ghcr.io/google/cadvisor:v0.61.1
  docker.elastic.co/elasticsearch/elasticsearch:9.6.0 docker.elastic.co/logstash/logstash:9.6.0
  nginxinc/nginx-unprivileged:alpine redis:8-alpine postgres:17-alpine alpine/helm:4.3.3 python:3.12-slim nginx:alpine
  docker.elastic.co/kibana/kibana:9.6.0 docker.elastic.co/beats/filebeat:9.6.0
)

log "Пакеты"
apt-get update -y
apt-get install -y git-lfs tig shellcheck yamllint python3-venv apache2-utils

log "Helm 4"
if ! helm version --short 2>/dev/null | grep -q '^v4'; then
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 | bash
fi

log "Kustomize ${KUSTOMIZE_VERSION}"
if ! kustomize version 2>/dev/null | grep -q "${KUSTOMIZE_VERSION}"; then
  curl -fsSL "https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2Fv${KUSTOMIZE_VERSION}/kustomize_v${KUSTOMIZE_VERSION}_linux_${ARCH}.tar.gz" \
    | tar -xz -C /usr/local/bin kustomize
fi

log "istioctl ${ISTIO_VERSION}"
if ! /usr/local/bin/istioctl version --remote=false 2>/dev/null | grep -q "${ISTIO_VERSION}"; then
  tmp=$(mktemp -d)
  curl -fsSL "https://github.com/istio/istio/releases/download/${ISTIO_VERSION}/istio-${ISTIO_VERSION}-linux-${ARCH}.tar.gz" | tar -xz -C "$tmp"
  install -m 0755 "$tmp/istio-${ISTIO_VERSION}/bin/istioctl" /usr/local/bin/istioctl
  rm -rf /opt/istio && mv "$tmp/istio-${ISTIO_VERSION}" /opt/istio && rm -rf "$tmp"   # samples/addons — для ЛР 5
fi

log "Elasticsearch: vm.max_map_count"
if [ "$(sysctl -n vm.max_map_count)" -lt 262144 ]; then   # в Ubuntu 24.04 значение по умолчанию уже больше
  echo 'vm.max_map_count=262144' > /etc/sysctl.d/90-elasticsearch.conf
  sysctl -q --system
fi

log "Docker: реестр GitLab по HTTP (${REGISTRY})"
DJ=/etc/docker/daemon.json
[ -s "$DJ" ] || echo '{}' > "$DJ"
if ! jq -e --arg r "$REGISTRY" '(."insecure-registries" // []) | index($r)' "$DJ" >/dev/null; then
  jq --arg r "$REGISTRY" '."insecure-registries" = ((."insecure-registries" // []) + [$r] | unique)' "$DJ" > "$DJ.new" && mv "$DJ.new" "$DJ"
  # insecure-registries применяется без перезапуска: работающие контейнеры не останавливаются
  systemctl reload docker
fi

log "Автодополнение"
cat > /etc/profile.d/devops-advanced.sh <<'PROFILE'
source <(helm completion bash) 2>/dev/null
source <(kustomize completion bash) 2>/dev/null
source <(istioctl completion bash) 2>/dev/null
export PATH="$PATH:/opt/istio/bin"
PROFILE
grep -q devops-advanced "${STUDENT_HOME}/.bashrc" || \
  echo '[ -r /etc/profile.d/devops-advanced.sh ] && . /etc/profile.d/devops-advanced.sh  # devops-advanced' >> "${STUDENT_HOME}/.bashrc"
sudo -u "${STUDENT_USER}" mkdir -p "${STUDENT_HOME}/advanced"

log "Предзагрузка образов"
for img in "${IMAGES[@]}"; do
  docker image inspect "$img" >/dev/null 2>&1 && continue
  for try in 1 2 3; do docker pull -q "$img" && break; echo "WARN: попытка $try загрузить $img"; sleep 15; done
done

log "Minikube: базовый образ и компоненты Kubernetes (ЛР 5)"
# Отдельный профиль, чтобы не зафиксировать параметры профиля adv, который создаёт слушатель
if ! ls "${STUDENT_HOME}"/.minikube/cache/preloaded-tarball/*containerd*.lz4 >/dev/null 2>&1; then
  sudo -u "${STUDENT_USER}" -H minikube start -p cache --driver=docker --download-only || echo "WARN: загрузка для Minikube не удалась"
  sudo -u "${STUDENT_USER}" -H minikube delete -p cache >/dev/null 2>&1 || true
fi

log "Docker на node1/node2 (цели развёртывания ЛР 3)"
NODES_PLAYBOOK="$(dirname "$(readlink -f "$0")")/advanced-nodes.yml"
if [ -f "$NODES_PLAYBOOK" ] && [ -f "${STUDENT_HOME}/labs/lab3/inventory.ini" ]; then
  sudo -u "${STUDENT_USER}" -H env ANSIBLE_HOST_KEY_CHECKING=False ANSIBLE_STDOUT_CALLBACK=default \
    ansible-playbook -i "${STUDENT_HOME}/labs/lab3/inventory.ini" "$NODES_PLAYBOOK" -e "registry=${REGISTRY}"
else
  echo "WARN: нет $NODES_PLAYBOOK или инвентаря — узлы не настроены"
fi

log "Версии"
helm version --short; kustomize version; istioctl version --remote=false
echo "READY $(date -Is)" > /var/lib/devops-advanced-ready
log "Готово"
