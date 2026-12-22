#!/usr/bin/env bash
# Демонстрация модуля 5 «Kubernetes» (по ЛР 5). Кластер kubeadm на node1+node2, Minikube профиля adv на рабочей VM.
# Шаг 1 (kubeadm) занимает ~8 минут, шаг 5 (Istio) — ~3 минуты. Перед показом остановите ELK и мониторинг.
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 5. Kubernetes"
STEPS=("kubeadm: кластер node1 + node2"
       "Minikube adv и манифесты «Каталога»"
       "Kustomize: dev и prod"
       "Helm: install, upgrade, rollback, test"
       "Istio: канарейка, отказы, mTLS"
       "Очистка")

L5="$DEMO_HOME/lab5"
K="kubectl --context adv"
step1() {
  workdir lab5; cp -rf "$COURSE_LABS/lab5/." .
  run cat cluster/kubeadm-config.yaml
  run_watch 'ansible-playbook -i ~/labs/lab3/inventory.ini cluster/prepare.yml | tail -5'
  run 'scp -q cluster/kubeadm-config.yaml node1: && ssh node1 "sudo kubeadm reset -f >/dev/null 2>&1; sudo kubeadm init --config kubeadm-config.yaml | tail -12"'
  run 'mkdir -p ~/.kube && ssh node1 sudo cat /etc/kubernetes/admin.conf > ~/.kube/lab-cluster.yaml && sed -i "s#https://node1:6443#https://10.10.1.11:6443#" ~/.kube/lab-cluster.yaml'
  run 'export KUBECONFIG=~/.kube/config:~/.kube/lab-cluster.yaml; kubectl config get-contexts'
  run 'kubectl --kubeconfig ~/.kube/lab-cluster.yaml apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml >/dev/null && ssh node2 "sudo kubeadm reset -f >/dev/null 2>&1; sudo $(ssh node1 sudo kubeadm token create --print-join-command)" | tail -3'
  run 'sleep 30; kubectl --kubeconfig ~/.kube/lab-cluster.yaml get nodes -o wide'
}

step2() {
  cd "$L5" || return
  run 'minikube status -p adv >/dev/null 2>&1 || minikube start -p adv --cpus=4 --memory=8g --container-runtime=containerd'
  run 'minikube -p adv image build -t catalog:1.0 $COURSE_LABS/app | tail -2 && minikube -p adv image ls | grep catalog'
  run cat manifests/catalog.yaml
  run "$K apply -f manifests/catalog.yaml && $K -n catalog rollout status deploy/catalog"
  run "$K -n catalog get deploy,rs,pod,svc,cm"
  run "$K -n catalog run t --rm -i --restart=Never --image=busybox:1.37 -- wget -qO- http://catalog/health 2>/dev/null | head -1"
}

step3() {
  cd "$L5/kustomize" || return
  run 'tree . && cat overlays/prod/kustomization.yaml'
  run 'kustomize build overlays/prod | grep -E "^kind|name:|image:|replicas" | head -30'
  run 'docker build -q -t catalog:1.1 --build-arg APP_VERSION=1.1 $COURSE_LABS/app && minikube -p adv image load catalog:1.1'
  run "$K apply -k overlays/dev && $K apply -k overlays/prod"
  run "$K get deploy,hpa -n catalog-dev; $K get deploy,hpa -n catalog-prod"
  run "sed -i 's/APP_COLOR=.*/APP_COLOR=red/' overlays/dev/kustomization.yaml; $K diff -k overlays/dev | head -30"
}

step4() {
  cd "$L5/helm" || return
  run 'tree catalog && cat catalog/values.yaml'
  run 'helm lint catalog && helm template shop catalog | head -40'
  run "helm --kube-context adv upgrade --install shop catalog -n shop --create-namespace --wait"
  run "helm --kube-context adv upgrade shop catalog -n shop --set app.color=red --wait && helm --kube-context adv history shop -n shop"
  run "helm --kube-context adv rollback shop 1 -n shop --wait && helm --kube-context adv test shop -n shop"
  run "helm --kube-context adv list -A"
}

step5() {
  cd "$L5/istio" || return
  run "$K get ns istio-system >/dev/null 2>&1 || istioctl --context adv install --set profile=demo -y"
  run "$K create ns catalog-mesh 2>/dev/null; $K label ns catalog-mesh istio-injection=enabled --overwrite"
  run "$K -n catalog-mesh apply -f catalog-v1-v2.yaml -f gateway.yaml -f destinationrule.yaml -f vs-canary.yaml && $K -n catalog-mesh rollout status deploy/catalog-v2"
  run "$K -n catalog-mesh get pods"
  run cat vs-canary.yaml
  run "($K -n istio-system port-forward --address 0.0.0.0 svc/istio-ingressgateway 18080:80 >/dev/null 2>&1 &) ; sleep 3"
  run 'for i in $(seq 20); do curl -s localhost:18080/health | jq -r .version; done | sort | uniq -c'
  run 'curl -s -H "x-canary: true" localhost:18080/health | jq -c .'
  browser 18080 /
  run "$K -n catalog-mesh apply -f vs-fault.yaml && sleep 10"
  say "Половина ответов с задержкой 2 с, около 10 % — 503 (abort). timeout и retries этого же маршрута на внесённые отказы не действуют"
  run 'for i in $(seq 20); do curl -s -o /dev/null -w "%{http_code} %{time_total}\n" localhost:18080/health; done'
  run "$K -n catalog-mesh apply -f vs-canary.yaml -f peerauthentication.yaml"
  run "$K -n catalog run nomesh --rm -i --restart=Never --image=busybox:1.37 -- wget -T 3 -qO- http://catalog.catalog-mesh/health"
}

step6() {
  run 'pkill -f "port-forward.*18080"; true'
  run "$K delete ns catalog catalog-dev catalog-prod catalog-mesh shop --wait=false"
  run 'minikube stop -p adv'
  say "Кластер kubeadm оставляем: kubeadm reset -f на node1/node2 — если нужно освободить узлы для ЛР 3"
}

demo_main "$@"
