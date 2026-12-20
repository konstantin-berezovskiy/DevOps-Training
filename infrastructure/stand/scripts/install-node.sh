#!/usr/bin/env bash
# Подготовка управляемого узла для ЛР 3 (Ansible): node1, node2.
# ОС: Ubuntu 24.04 LTS. Запуск: sudo bash install-node.sh [<пользователь>]
# Узел намеренно «пустой»: Docker, nginx и т.п. ставят слушатели через Ansible.
set -euo pipefail
NODE_USER="${1:-${SUDO_USER:-student}}"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y python3 python3-apt openssh-server sudo
id "${NODE_USER}" >/dev/null 2>&1 || useradd -m -s /bin/bash "${NODE_USER}"
echo "${NODE_USER} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/90-${NODE_USER}"
chmod 0440 "/etc/sudoers.d/90-${NODE_USER}"
echo "READY" > /var/lib/devops-course-ready
