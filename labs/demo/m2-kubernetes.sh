#!/usr/bin/env bash
# Демонстрация модуля 2 «Kubernetes» (по ЛР 2). Нужны образы hello:1.0 (шаг 3 модуля 1)
# и, для шага 7, eshopweb:1.0 / eshoppublicapi:1.0 (шаг 5 модуля 1).
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 2. Kubernetes"
STEPS=("Кластер Minikube и образы"
       "kubectl и Pod"
       "Deployment: самовосстановление и масштабирование"
       "Service: ClusterIP и NodePort"
       "ConfigMap, Secret, пробы"
       "Обновление и откат"
       "eShopOnWeb в Kubernetes"
       "Очистка")

hello_url() { echo "http://$(minikube ip):30080"; }

step1() {
  workdir lab2
  cp -rf "$COURSE_LABS/lab2/hello/." .
  if minikube status >/dev/null 2>&1; then say "Кластер уже запущен"
  else run minikube start --driver=docker --cpus=2 --memory=6g; fi
  run kubectl get nodes -o wide
  run 'kubectl get pods -A'
  run minikube addons enable metrics-server
  say "Образы собраны локально — загружаем их в кластер"
  require_image hello:1.0 "Выполните шаг 3 модуля 1 (./m1-docker.sh 3)" || return
  docker image inspect hello:2.0 >/dev/null 2>&1 || run docker build -t hello:2.0 -f Dockerfile.v2 .
  run minikube image load hello:1.0 hello:2.0
  run 'minikube image ls | grep hello'
}

step2() {
  cd "$DEMO_HOME/lab2" || return
  run kubectl config get-contexts
  run 'kubectl api-resources | head -15'
  run 'kubectl explain pod.spec.containers | head -20'
  say "Императивно"
  run kubectl run web --image=nginx:alpine --port=80
  run 'kubectl wait --for=condition=Ready pod/web --timeout=60s; kubectl get pods -o wide'
  run 'kubectl describe pod web | tail -8'
  run "kubectl exec web -- sh -c 'hostname; wget -qO- localhost | head -4'"
  say "Декларативно"
  run cat pod.yaml
  run kubectl apply -f pod.yaml
  run kubectl get pods --show-labels
  run kubectl delete pod hello-pod web
  run kubectl get pods
}

step3() {
  cd "$DEMO_HOME/lab2" || return
  run cat deployment.yaml
  run kubectl apply -f deployment.yaml
  run 'kubectl rollout status deployment hello; kubectl get deploy,rs,pods -l app=hello'
  say "Удаляем под — ReplicaSet создаёт новый"
  run 'kubectl delete pod $(kubectl get pods -l app=hello -o name | head -1) --wait=false; sleep 2; kubectl get pods -l app=hello'
  run 'kubectl scale deployment hello --replicas=5; sleep 3; kubectl get pods -l app=hello'
  run kubectl scale deployment hello --replicas=3
}

step4() {
  cd "$DEMO_HOME/lab2" || return
  run kubectl expose deployment hello --port=80 --target-port=5000 --name=hello-internal
  run 'kubectl get svc hello-internal; kubectl get endpointslices -l kubernetes.io/service-name=hello-internal'
  say "Балансировка между подами внутри кластера"
  run "kubectl run curl --image=curlimages/curl --rm -i --restart=Never -- sh -c 'for i in 1 2 3 4 5 6; do curl -s hello-internal | grep -o \"<b>hello-[^<]*\"; done'"
  run cat service.yaml
  run kubectl apply -f service.yaml
  run 'curl -s $(hello_url)/health; echo'
  say "Браузер: проброс порта 8080 стенда в сервис"
  run 'pkill -f "port-forward.*svc/hello " ; kubectl port-forward --address 0.0.0.0 svc/hello 8080:80 >/dev/null 2>&1 &'
  browser 8080
}

step5() {
  cd "$DEMO_HOME/lab2" || return
  run cat config.yaml
  run kubectl apply -f config.yaml
  run "kubectl get secret hello-secret -o jsonpath='{.data.API_TOKEN}' | base64 -d; echo"
  run kubectl apply -f deployment-v2.yaml
  run kubectl rollout status deployment hello
  run 'curl -s $(hello_url) | grep -o "Версия: <b>[^<]*"'
  run kubectl exec deploy/hello -- printenv API_TOKEN
  say "ConfigMap изменили — поды подхватят значение только после перезапуска"
  run "kubectl patch configmap hello-config -p '{\"data\":{\"APP_COLOR\":\"teal\"}}'"
  run 'kubectl rollout restart deployment hello && kubectl rollout status deployment hello'
  run 'curl -s $(hello_url) | grep -o "цвет: <b>[^<]*"'
  run 'kubectl top pods -l app=hello'
}

step6() {
  run "kubectl patch configmap hello-config --type=json -p '[{\"op\":\"remove\",\"path\":\"/data/APP_VERSION\"}]' 2>/dev/null; true"
  run 'kubectl set image deployment/hello hello=hello:2.0 && kubectl annotate deployment/hello kubernetes.io/change-cause="Версия 2.0" --overwrite'
  run kubectl rollout status deployment hello
  run 'kubectl rollout history deployment hello; kubectl get rs -l app=hello'
  say "Неудачное обновление: такого образа нет"
  run 'kubectl set image deployment/hello hello=hello:3.0 && kubectl annotate deployment/hello kubernetes.io/change-cause="Версия 3.0 (ошибка)" --overwrite'
  run 'kubectl rollout status deployment hello --timeout=30s; kubectl get pods -l app=hello'
  run kubectl rollout undo deployment hello
  run 'kubectl rollout status deployment hello; kubectl rollout history deployment hello'
}

step7() {
  require_image eshopweb:1.0 "Выполните шаг 5 модуля 1 (./m1-docker.sh 5)" || return
  run 'minikube image ls | grep -q eshopweb || minikube image load eshopweb:1.0 eshoppublicapi:1.0'
  cd "$COURSE_LABS/lab2/eshop" || return
  run ls
  run kubectl apply -f .
  run 'kubectl -n eshop rollout status deploy/web; kubectl -n eshop get all'
  run 'curl -s -o /dev/null -w "%{http_code}\n" http://$(minikube ip):30106/'
  run 'pkill -f "port-forward.*svc/web"; kubectl -n eshop port-forward --address 0.0.0.0 svc/web 5106:80 >/dev/null 2>&1 &'
  browser 5106
  run 'kubectl -n eshop scale deploy/web --replicas=3; sleep 5; kubectl -n eshop get pods -o wide'
  run 'kubectl get events -n eshop --sort-by=.lastTimestamp | tail -8'
}

step8() {
  run 'pkill -f "kubectl.*port-forward"; true'
  run 'kubectl delete ns eshop --ignore-not-found; kubectl delete deploy/hello svc/hello svc/hello-internal cm/hello-config secret/hello-secret --ignore-not-found'
  run kubectl get all
  say "Кластер можно остановить: minikube stop"
}

demo_main "$@"
