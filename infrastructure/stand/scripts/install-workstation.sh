#!/usr/bin/env bash
# Установка инструментов рабочей станции слушателя курса
# «DevOps для инженеров. Базовый уровень».
# ОС: Ubuntu 24.04 LTS. Запуск: sudo bash install-workstation.sh [<пользователь>]
# Используется и в Azure (cloud-init), и локально (Vagrant).
set -euo pipefail

STUDENT_USER="${1:-${SUDO_USER:-student}}"
export DEBIAN_FRONTEND=noninteractive
ARCH="$(dpkg --print-architecture)"
CODENAME="$(. /etc/os-release && echo "$VERSION_CODENAME")"
log() { echo -e "\n=== $* ==="; }

log "Базовые пакеты"
apt-get update -y
apt-get install -y ca-certificates curl gnupg lsb-release apt-transport-https \
  software-properties-common git jq tree unzip make vim nano htop \
  python3 python3-pip python3-venv sshpass bash-completion conntrack
install -m 0755 -d /etc/apt/keyrings

log "Docker Engine + Compose plugin"
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${CODENAME} stable" \
  > /etc/apt/sources.list.d/docker.list

log "HashiCorp (Terraform)"
curl -fsSL https://apt.releases.hashicorp.com/gpg | gpg --dearmor --yes -o /etc/apt/keyrings/hashicorp.gpg
echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com ${CODENAME} main" \
  > /etc/apt/sources.list.d/hashicorp.list

log "Azure CLI"
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor --yes -o /etc/apt/keyrings/microsoft.gpg
echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/azure-cli/ ${CODENAME} main" \
  > /etc/apt/sources.list.d/azure-cli.list

log "PowerShell 7 (удалённое управление по SSH)"
echo "deb [arch=${ARCH} signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/ubuntu/24.04/prod ${CODENAME} main" \
  > /etc/apt/sources.list.d/microsoft-prod.list

log "Kubernetes (kubectl), последняя стабильная минорная версия"
K8S_MINOR="$(curl -fsSL https://dl.k8s.io/release/stable.txt | cut -d. -f1,2)"
curl -fsSL "https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/Release.key" | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes.gpg] https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/ /" \
  > /etc/apt/sources.list.d/kubernetes.list

log "Ansible (PPA)"
add-apt-repository -y ppa:ansible/ansible

apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
  terraform azure-cli kubectl ansible powershell

# PowerShell Remoting по SSH: Enter-PSSession -HostName <ip> -UserName student
echo 'Subsystem powershell /usr/bin/pwsh -sshs -NoLogo' > /etc/ssh/sshd_config.d/50-powershell.conf
systemctl reload ssh || systemctl reload sshd || true

log "Minikube"
curl -fsSLo /tmp/minikube "https://storage.googleapis.com/minikube/releases/latest/minikube-linux-${ARCH}"
install -m 0755 /tmp/minikube /usr/local/bin/minikube && rm -f /tmp/minikube

log "Helm (для дополнительных заданий)"
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

log "Пользователь ${STUDENT_USER}: группа docker, автодополнение"
id "${STUDENT_USER}" >/dev/null 2>&1 || useradd -m -s /bin/bash "${STUDENT_USER}"
usermod -aG docker "${STUDENT_USER}"
STUDENT_HOME="$(getent passwd "${STUDENT_USER}" | cut -d: -f6)"
cat > /etc/profile.d/devops-course.sh <<'PROFILE'
source <(kubectl completion bash) 2>/dev/null
source <(minikube completion bash) 2>/dev/null
alias k=kubectl
complete -o default -F __start_kubectl k
complete -C /usr/bin/terraform terraform
PROFILE
sudo -u "${STUDENT_USER}" mkdir -p "${STUDENT_HOME}/labs"
# Переменные курса и автодополнение и в нелогин-терминалах (VS Code Remote-SSH)
grep -q devops-course "${STUDENT_HOME}/.bashrc" 2>/dev/null || cat >> "${STUDENT_HOME}/.bashrc" <<'RC'
# devops-course
for f in /etc/profile.d/devops-lab-env.sh /etc/profile.d/devops-course.sh; do [ -r "$f" ] && . "$f"; done
RC

log "Предзагрузка образов (экономит время на занятии)"
for img in nginx:alpine python:3.12-slim mcr.microsoft.com/dotnet/sdk:11.0 mcr.microsoft.com/dotnet/aspnet:11.0; do
  for try in 1 2 3; do docker pull -q "$img" && break; echo "WARN: попытка $try загрузить $img не удалась"; sleep 20; done
done

log "Версии"
docker --version; docker compose version; kubectl version --client; minikube version --short
ansible --version | head -1; terraform version | head -1; pwsh -v; az version -o tsv 2>/dev/null | head -1 || true
echo "READY" > /var/lib/devops-course-ready
log "Готово. Перелогиньтесь, чтобы группа docker применилась."
