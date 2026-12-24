#!/usr/bin/env bash
# Прогон ЛР 5 на workstation (для преподавателя): кластер kubeadm на node1/node2, Minikube (профиль adv),
# манифесты, Kustomize, Helm, Istio.   bash lab5-check.sh [<папка advanced/labs>] [--skip-kubeadm]
set -u
L=${1:-$HOME/course/advanced/labs}; R=0; SKIP_KUBEADM=0; [ "${2:-}" = --skip-kubeadm ] && SKIP_KUBEADM=1
ok(){ echo "OK   $*"; }; bad(){ echo "FAIL $*"; R=1; }
t0=$(date +%s); step(){ echo "--- $* ($(( $(date +%s)-t0 )) c)"; }
INV=$HOME/labs/lab3/inventory.ini; export ANSIBLE_HOST_KEY_CHECKING=False
K="kubectl --context adv"

if [ $SKIP_KUBEADM = 0 ]; then
  step "1. kubeadm: подготовка узлов"
  ansible-playbook -i "$INV" "$L/lab5/cluster/prepare.yml" > /tmp/prepare.log 2>&1 && ok "prepare.yml" || { bad prepare.yml; tail -20 /tmp/prepare.log; }
  step "1. kubeadm init на node1"
  scp -q "$L/lab5/cluster/kubeadm-config.yaml" node1:/tmp/
  ssh node1 'sudo test -f /etc/kubernetes/admin.conf || sudo kubeadm init --config /tmp/kubeadm-config.yaml > /tmp/init.log 2>&1; mkdir -p ~/.kube; sudo cp /etc/kubernetes/admin.conf ~/.kube/config; sudo chown $(id -u):$(id -g) ~/.kube/config' \
    && ok "kubeadm init" || bad "kubeadm init"
  ssh node1 'kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml >/dev/null' && ok flannel || bad flannel
  JOIN=$(ssh node1 'sudo kubeadm token create --print-join-command')
  ssh node2 "sudo test -f /etc/kubernetes/kubelet.conf || sudo $JOIN > /tmp/join.log 2>&1" && ok "kubeadm join node2" || bad "join"
  mkdir -p ~/.kube; scp -q node1:.kube/config ~/.kube/lab-cluster.yaml
  sed -i 's#https://node1:6443#https://10.10.1.11:6443#' ~/.kube/lab-cluster.yaml   # имя node1 есть в сертификате API
  for i in $(seq 1 30); do [ "$(kubectl --kubeconfig ~/.kube/lab-cluster.yaml get nodes --no-headers 2>/dev/null | grep -c ' Ready')" = 2 ] && break; sleep 10; done
  kubectl --kubeconfig ~/.kube/lab-cluster.yaml get nodes -o wide
  [ "$(kubectl --kubeconfig ~/.kube/lab-cluster.yaml get nodes --no-headers | grep -c ' Ready')" = 2 ] && ok "2 узла Ready" || bad "узлы не Ready"
  kubectl --kubeconfig ~/.kube/lab-cluster.yaml create deployment web --image=nginx:alpine --replicas=2 --dry-run=client -o yaml | kubectl --kubeconfig ~/.kube/lab-cluster.yaml apply -f - >/dev/null
  kubectl --kubeconfig ~/.kube/lab-cluster.yaml rollout status deploy/web --timeout=180s >/dev/null && ok "nginx на кластере kubeadm" || bad "deploy на kubeadm"
  kubectl --kubeconfig ~/.kube/lab-cluster.yaml get pods -o wide | awk 'NR>1{print "  "$1, $7}'
fi

step "2. Minikube adv"
minikube status -p adv >/dev/null 2>&1 || minikube start -p adv --driver=docker --cpus=4 --memory=7g > /tmp/mk.log 2>&1
minikube -p adv addons enable metrics-server >/dev/null 2>&1   # метрики для HPA
minikube status -p adv >/dev/null && ok "minikube adv" || { bad minikube; tail /tmp/mk.log; }
minikube -p adv image build -t catalog:1.0 "$L/app" > /tmp/mkb.log 2>&1 && ok "образ catalog:1.0 в Minikube" || { bad "image build"; tail /tmp/mkb.log; }
docker build -q -t catalog:1.1 --build-arg APP_VERSION=1.1 "$L/app" >/dev/null && minikube -p adv image load catalog:1.1 >/dev/null 2>&1 \
  && minikube -p adv image ls | grep -q "catalog:1.1" && ok "образ catalog:1.1" || bad "образ 1.1"

step "2. манифесты"
$K apply -f "$L/lab5/manifests/catalog.yaml" >/dev/null && $K -n catalog rollout status deploy/catalog --timeout=120s >/dev/null && ok "catalog.yaml" || bad "catalog.yaml"
$K -n catalog delete pod t --ignore-not-found >/dev/null
$K -n catalog run t --rm -i --restart=Never --image=busybox:1.37 -- sh -c 'for i in $(seq 10); do wget -T 3 -qO- http://catalog/health && break; sleep 2; done' 2>/dev/null | grep -q minikube && ok "Service отвечает" || bad "Service"

step "3. Kustomize"
for o in dev prod; do kustomize build "$L/lab5/kustomize/overlays/$o" | $K apply -f - >/dev/null && ok "overlay $o" || bad "overlay $o"; done
$K -n catalog-dev rollout status deploy/dev-catalog --timeout=120s >/dev/null && ok "dev-catalog" || bad dev-catalog
$K -n catalog-prod rollout status deploy/catalog --timeout=180s >/dev/null && ok "prod catalog" || bad "prod catalog"
[ "$($K -n catalog-prod get deploy catalog -o jsonpath='{.spec.template.spec.containers[0].image}')" = catalog:1.1 ] && ok "prod: образ 1.1" || bad "prod image"
$K diff -k "$L/lab5/kustomize/overlays/prod" >/dev/null; [ $? -le 1 ] && ok "kubectl diff -k" || bad "kubectl diff"

step "4. Helm"
helm --kube-context adv lint "$L/lab5/helm/catalog" >/dev/null && ok "helm lint" || bad "helm lint"
helm --kube-context adv uninstall shop -n shop --wait >/dev/null 2>&1   # повторный прогон: история с ревизии 1
helm --kube-context adv upgrade --install shop "$L/lab5/helm/catalog" -n shop --create-namespace --wait >/dev/null && ok "helm install shop" || bad "helm install"
helm --kube-context adv upgrade shop "$L/lab5/helm/catalog" -n shop --set app.color=red --wait >/dev/null && ok "helm upgrade" || bad "helm upgrade"
helm --kube-context adv rollback shop 1 -n shop --wait >/dev/null && ok "helm rollback" || bad "helm rollback"
helm --kube-context adv test shop -n shop >/dev/null && ok "helm test" || bad "helm test"
helm --kube-context adv history shop -n shop | tail -3
helm --kube-context adv upgrade --install podinfo oci://ghcr.io/stefanprodan/charts/podinfo -n shop --wait >/dev/null && ok "чарт из OCI-реестра (podinfo)" || bad podinfo

step "5. Istio"
$K get ns istio-system >/dev/null 2>&1 || istioctl --context adv install --set profile=demo -y > /tmp/istio.log 2>&1
$K -n istio-system rollout status deploy/istiod --timeout=300s >/dev/null && ok "istiod" || { bad istiod; tail /tmp/istio.log; }
$K create ns catalog-mesh --dry-run=client -o yaml | $K apply -f - >/dev/null
$K label ns catalog-mesh istio-injection=enabled --overwrite >/dev/null
for f in catalog-v1-v2 gateway destinationrule vs-canary; do $K -n catalog-mesh apply -f "$L/lab5/istio/$f.yaml" >/dev/null || bad "$f"; done
$K -n catalog-mesh rollout status deploy/catalog-v1 --timeout=180s >/dev/null && $K -n catalog-mesh rollout status deploy/catalog-v2 --timeout=180s >/dev/null && ok "v1 и v2 с sidecar" || bad "v1/v2"
$K -n catalog-mesh get pod -l version=v1 -o jsonpath='{.items[0].spec.initContainers[*].name} {.items[0].spec.containers[*].name}' | grep -qw istio-proxy && ok "sidecar istio-proxy внедрён" || bad "нет sidecar"
pkill -f "port-forward.*18080" 2>/dev/null; $K -n istio-system port-forward svc/istio-ingressgateway 18080:80 >/dev/null 2>&1 & PF=$!; sleep 4
v2=0; for i in $(seq 1 50); do curl -s localhost:18080/health | grep -q '"version":"2.0"' && v2=$((v2+1)); done
echo "  v2 получил $v2 из 50 запросов (ожидается ~10)"; [ $v2 -ge 3 ] && [ $v2 -le 20 ] && ok "канарейка 80/20" || bad "распределение 80/20"
curl -s -H "x-canary: true" localhost:18080/health | grep -q '"version":"2.0"' && ok "маршрут по заголовку" || bad "заголовок x-canary"
$K -n catalog-mesh apply -f "$L/lab5/istio/vs-fault.yaml" >/dev/null; sleep 10   # istiod раздаёт конфигурацию прокси
bad5=0; for i in $(seq 1 40); do c=$(curl -s -o /dev/null -w "%{http_code}" localhost:18080/health); [ "$c" != 200 ] && bad5=$((bad5+1)); done
echo "  отказов при fault injection: $bad5 из 40 (ожидается ~5)"; [ $bad5 -ge 2 ] && ok "внесение отказов" || bad "fault injection"
$K -n catalog-mesh apply -f "$L/lab5/istio/vs-canary.yaml" >/dev/null; sleep 5
$K -n catalog-mesh apply -f "$L/lab5/istio/peerauthentication.yaml" >/dev/null
$K -n catalog run nomesh --rm -i --restart=Never --image=busybox:1.37 -- wget -T 3 -qO- http://catalog.catalog-mesh/health >/dev/null 2>&1 && bad "mTLS STRICT пропустил запрос без sidecar" || ok "mTLS STRICT: запрос без sidecar отклонён"
kill $PF 2>/dev/null
echo "=== ЛР 5: $([ $R = 0 ] && echo ВСЁ OK || echo ЕСТЬ ОШИБКИ), $(( $(date +%s)-t0 )) c"
exit $R
