#!/usr/bin/env bash
# Прогон ЛР 2 на workstation (проверка стенда преподавателем). Запуск: bash lab2-check.sh <папка курса labs>
set -u   # без pipefail: curl | grep -q даёт SIGPIPE (код 23) у curl
L=${1:-$HOME/course/labs}; R=0
ok(){ echo "OK   $*"; }; bad(){ echo "FAIL $*"; R=1; }
t0=$(date +%s); step(){ echo "--- $* ($(( $(date +%s)-t0 )) c)"; }
step "0. minikube"
minikube status >/dev/null 2>&1 || minikube start --driver=docker --cpus=2 --memory=6g
kubectl wait --for=condition=Ready node/minikube --timeout=180s && ok node Ready || bad node
minikube addons enable metrics-server >/dev/null
step "0. образы"
cd "$L/lab1/app" 2>/dev/null || cd ~/labs/lab1/app
[ -f Dockerfile ] || cp "$L/lab1/solution/Dockerfile" "$L/lab1/solution/.dockerignore" .
docker build -q -t hello:1.0 . >/dev/null && docker build -q -t hello:2.0 -f "$L/lab2/hello/Dockerfile.v2" . >/dev/null && ok hello images || bad hello images
docker image inspect eshopweb:1.0 eshoppublicapi:1.0 >/dev/null 2>&1 || { echo "нет образов eShop — сборка"; (cd "$([ -d ~/labs/lab1/eshop/src ] && echo ~/labs/lab1/eshop || echo ~/EshopOnWebDN11)" && docker compose -f compose.lab.yaml build -q) ; }
s=$(date +%s); minikube image load hello:1.0 hello:2.0 eshopweb:1.0 eshoppublicapi:1.0 && ok "image load $(( $(date +%s)-s )) c" || bad image load
H="$L/lab2/hello"
step "1. pod"
kubectl run web --image=nginx:alpine --port=80 >/dev/null; kubectl wait --for=condition=Ready pod/web --timeout=90s >/dev/null && ok pod web || bad pod web
kubectl apply -f $H/pod.yaml >/dev/null; kubectl wait --for=condition=Ready pod/hello-pod --timeout=60s >/dev/null && ok hello-pod || bad hello-pod
kubectl delete pod web hello-pod --wait=false >/dev/null
step "2. deployment"
kubectl apply -f $H/deployment.yaml >/dev/null; kubectl rollout status deploy/hello --timeout=90s >/dev/null && ok deploy 3/3 || bad deploy
kubectl delete $(kubectl get pods -l app=hello -o name | head -1) --wait=false >/dev/null; sleep 8
[ "$(kubectl get deploy hello -o jsonpath='{.status.readyReplicas}')" = 3 ] && ok selfheal || bad selfheal
step "3. service"
kubectl expose deployment hello --port=80 --target-port=5000 --name=hello-internal >/dev/null
n=$(kubectl run curl --image=curlimages/curl --rm -i --restart=Never -- sh -c 'for i in $(seq 12); do curl -s hello-internal | grep -o "<b>hello-[^<]*"; done' 2>/dev/null | sort -u | wc -l)
[ "$n" -ge 2 ] && ok "ClusterIP балансирует ($n подов)" || bad "ClusterIP ($n)"
kubectl apply -f $H/service.yaml >/dev/null; sleep 2
curl -sf http://$(minikube ip):30080/health >/dev/null && ok NodePort || bad NodePort
kubectl port-forward --address 0.0.0.0 svc/hello 8080:80 >/dev/null 2>&1 & PF=$!; sleep 3
curl -sf localhost:8080/health >/dev/null && ok port-forward || bad port-forward; kill $PF
step "4. config"
kubectl apply -f $H/config.yaml >/dev/null
[ "$(kubectl get secret hello-secret -o jsonpath='{.data.API_TOKEN}' | base64 -d)" = s3cr3t-token ] && ok secret || bad secret
kubectl apply -f $H/deployment-v2.yaml >/dev/null; kubectl rollout status deploy/hello --timeout=120s >/dev/null
curl -s http://$(minikube ip):30080 | grep -q "1.0-config" && ok configmap env || bad configmap env
[ "$(kubectl exec deploy/hello -- printenv API_TOKEN)" = s3cr3t-token ] && ok secret env || bad secret env
kubectl patch configmap hello-config -p '{"data":{"APP_COLOR":"teal"}}' >/dev/null
kubectl rollout restart deploy/hello >/dev/null; kubectl rollout status deploy/hello --timeout=120s >/dev/null
for i in $(seq 30); do grep -q teal <<<"$(curl -s http://$(minikube ip):30080)" && break; sleep 2; done  # старые поды до 30 с в Terminating
grep -q teal <<<"$(curl -s http://$(minikube ip):30080)" && ok "configmap+restart" || bad "configmap+restart"
sleep 45; kubectl top pods -l app=hello >/dev/null 2>&1 && ok "kubectl top" || echo "WARN kubectl top ещё без данных"
step "5. rollout"
kubectl patch configmap hello-config --type=json -p '[{"op":"remove","path":"/data/APP_VERSION"}]' >/dev/null
( for i in $(seq 120); do c=$(curl -s -o /dev/null -w "%{http_code}" http://$(minikube ip):30080/health); echo $c; sleep 0.5; done ) > /tmp/poll.txt & P=$!
kubectl set image deployment/hello hello=hello:2.0 >/dev/null
kubectl annotate deployment/hello kubernetes.io/change-cause="Версия 2.0" --overwrite >/dev/null
kubectl rollout status deploy/hello --timeout=180s >/dev/null; kill $P 2>/dev/null; wait $P 2>/dev/null
nb=$(grep -vc 200 /tmp/poll.txt); [ "$nb" = 0 ] && ok "rolling update без ошибок ($(wc -l </tmp/poll.txt) запросов)" || bad "rolling update: $nb не-200"
for i in $(seq 20); do grep -q '"2.0"' <<<"$(curl -s http://$(minikube ip):30080/health)" && break; sleep 2; done  # старые поды до 30 с в Terminating
curl -s http://$(minikube ip):30080/health | grep -q '"2.0"' && ok version 2.0 || bad version 2.0
kubectl set image deployment/hello hello=hello:3.0 >/dev/null
kubectl rollout status deploy/hello --timeout=40s >/dev/null 2>&1 && bad "3.0 неожиданно прошёл" || ok "3.0 завис как ожидалось"
curl -sf http://$(minikube ip):30080/health >/dev/null && ok "сервис жив при неудачном rollout" || bad "сервис упал"
kubectl get pods -l app=hello --no-headers | grep -E "ErrImagePull|ImagePullBackOff" -q && ok ImagePullBackOff || bad "нет ImagePullBackOff"
kubectl rollout undo deploy/hello >/dev/null; kubectl rollout status deploy/hello --timeout=90s >/dev/null
[ "$(kubectl get deploy hello -o jsonpath='{.spec.template.spec.containers[0].image}')" = hello:2.0 ] && ok undo || bad undo
kubectl rollout history deploy/hello
step "6. eshop"
kubectl apply -f "$L/lab2/eshop" >/dev/null
kubectl -n eshop rollout status deploy/web --timeout=240s >/dev/null && kubectl -n eshop rollout status deploy/api --timeout=240s >/dev/null && ok eshop rollout || bad eshop rollout
sleep 5
c1=$(curl -s -o /dev/null -w "%{http_code}" http://$(minikube ip):30106/); c2=$(curl -s -o /dev/null -w "%{http_code}" http://$(minikube ip):30200/swagger/index.html)
[ "$c1" = 200 ] && ok "web $c1" || bad "web $c1"; [ "$c2" = 200 ] && ok "api $c2" || bad "api $c2"
kubectl -n eshop port-forward --address 0.0.0.0 svc/web 5106:80 >/dev/null 2>&1 & PF=$!; sleep 3
[ "$(curl -s -o /dev/null -w "%{http_code}" localhost:5106/)" = 200 ] && ok "port-forward 5106" || bad "port-forward 5106"; kill $PF
kubectl -n eshop scale deploy/web --replicas=3 >/dev/null; kubectl -n eshop rollout status deploy/web --timeout=180s >/dev/null && ok "scale 3" || bad "scale 3"
kubectl -n eshop get pods; kubectl -n eshop top pods 2>/dev/null
step "доп. HPA"
kubectl autoscale deployment hello --cpu=50% --min=2 --max=6 >/dev/null 2>&1 || kubectl autoscale deployment hello --cpu-percent=50 --min=2 --max=6 >/dev/null
sleep 30; kubectl get hpa hello --no-headers && ok hpa || bad hpa
step "7. очистка"
kubectl delete hpa hello >/dev/null; kubectl delete -f $H/service.yaml -f $H/deployment-v2.yaml -f $H/config.yaml >/dev/null; kubectl delete svc hello-internal >/dev/null
kubectl get all
echo "=== ЛР 2: $([ $R = 0 ] && echo ВСЁ OK || echo ЕСТЬ ОШИБКИ), $(( $(date +%s)-t0 )) c"
exit $R
