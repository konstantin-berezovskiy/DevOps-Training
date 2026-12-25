#!/usr/bin/env bash
# Готовит файлы targets/ для Prometheus: адрес кластера, сертификат и токен, список узлов.
#   KUBECONFIG=~/.kube/final ./setup.sh
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p targets
export KUBECONFIG=${KUBECONFIG:-$HOME/.kube/final}
umask 077
kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > targets/ca.crt
kubectl -n monitoring get secret prometheus-token -o jsonpath='{.data.token}' | base64 -d > targets/token
API=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
sed "s|https://CLUSTER|$API|; s|replacement: CLUSTER|replacement: ${API#https://}|" prometheus.yml.tpl > prometheus.yml
kubectl get nodes -o json | jq '[.items[] | {targets: [(.status.addresses[] | select(.type=="InternalIP").address) + ":9100"], labels: {node: .metadata.name}}]' > targets/nodes.json
chmod 644 prometheus.yml
[ -s targets/token ] && [ -s targets/ca.crt ] || { echo "Нет токена или сертификата: выполнен ли site.yml?"; exit 1; }
echo "Кластер $API, узлы: $(jq -r '[.[].labels.node] | join(", ")' targets/nodes.json)"
