#!/usr/bin/env bash
# Прогон этапов 4-8 итоговой работы через API (для преподавателя). Этапы 1-3 уже выполнены, GitLab запущен.
#   bash final-run.sh <этап>...   этапы: helm ci production monitoring incident rollback quiz tasks
#   WORK=~/final                  каталог работы
set -u
WORK=${WORK:-$HOME/final}; L=$(cd "$(dirname "$0")/.." && pwd)
export KUBECONFIG=$HOME/.kube/final
IP=$(hostname -I | awk '{print $1}'); API=http://$IP:8929/api/v4; REG=$IP:5050/root/shop; P=root%2Fshop; R=0
ok(){ echo "OK   $* ($SECONDS c)"; }; bad(){ echo "FAIL $* ($SECONDS c)"; R=1; }
TF=$HOME/.gitlab-check-token
if [ ! -s "$TF" ]; then
  T="glpat-check$(openssl rand -hex 10)"
  docker exec gitlab gitlab-rails runner "u=User.find_by_username('root'); t=u.personal_access_tokens.create!(name:'final-check', scopes:[:api,:write_repository,:create_runner], expires_at: 30.days.from_now); t.set_token('$T'); t.save!" \
    && (umask 077; echo "$T" > "$TF")
fi
TOKEN=$(cat "$TF"); H="PRIVATE-TOKEN: $TOKEN"
api(){ local m=$1 u=$2; shift 2; curl -sf -H "$H" -X "$m" "$API/$u" "$@"; }
last(){ api GET "projects/$P/pipelines?ref=main" | jq -r '.[0].id'; }
wait_pipe(){ for _ in $(seq 100); do s=$(api GET "projects/$P/pipelines/$1" | jq -r .status); case $s in success|failed|canceled|manual) break;; esac; sleep 3; done
  api GET "projects/$P/pipelines/$1/jobs?per_page=50" | jq -r '.[] | "  \(.stage)/\(.name): \(.status) \(.duration // 0 | floor) c"'
  [ "$s" = manual ] || [ "$s" = success ]; }
push(){ cd "$WORK/shop" && git add -A && git -c user.name=check -c user.email=check@lab commit -qm "$1"; old=$(last); git push -q "http://root:$TOKEN@$IP:8929/root/shop.git" main || return 1
  for _ in $(seq 20); do [ "$(last)" != "$old" ] && break; sleep 2; done; last; }

st_helm(){
  PW=$(cat ~/.gitlab-root-password)
  api GET "projects/$P" >/dev/null || api POST projects -d name=shop -d visibility=private >/dev/null
  DT=$(api POST "projects/$P/deploy_tokens" -d name=gitlab-deploy-token -d "scopes[]=read_registry" | jq -c '{u:.username,t:.token}')
  (umask 077; echo "$DT" > ~/.final-deploy-token)
  echo "$PW" | docker login -u root --password-stdin "$IP:5050" >/dev/null 2>&1 && ok "вход в реестр" || bad "вход в реестр"
  for c in backend web; do docker tag shop-$c:1.0 $REG/$c:1.0 && docker push -q $REG/$c:1.0 >/dev/null || bad "push $c"; done
  helm upgrade --install shop "$WORK/shop/chart" -n shop-production --create-namespace -f "$WORK/shop/chart/values-production.yaml" \
    --set image.registry=$REG --set image.tag=1.0 --set image.user="$(jq -r .u <<<"$DT")" --set image.password="$(jq -r .t <<<"$DT")" --wait --timeout 4m >/dev/null \
    && ok "helm: shop-production" || { bad helm; kubectl -n shop-production get pods; kubectl -n shop-production get events --sort-by=.lastTimestamp | tail -8; }
  curl -sf -m 5 http://$IP:8000/health && echo
}
st_ci(){
  docker exec gitlab-runner gitlab-runner list 2>&1 | grep -q Executor || {
    RT=$(api POST user/runners -d runner_type=instance_type -d run_untagged=true | jq -r .token); bash "$L/lab3/gitlab/gitlab-up.sh" register "$RT" >/dev/null && ok "раннер" || bad "раннер"; }
  api DELETE "projects/$P/variables/KUBECONFIG" >/dev/null
  jq -n --rawfile v "$KUBECONFIG" '{key:"KUBECONFIG",variable_type:"file",protected:true,value:$v}' | api POST "projects/$P/variables" -H 'Content-Type: application/json' -d @- >/dev/null && ok "KUBECONFIG" || bad "KUBECONFIG"
  cd "$WORK/shop"; [ -d .git ] || git init -q -b main
  id=$(push "feat: магазин и конвейер") && wait_pipe "$id" && ok "конвейер $id" || bad "конвейер"
  curl -sf -m 5 http://$IP:8001/health && echo
}
st_production(){
  id=$(last); j=$(api GET "projects/$P/pipelines/$id/jobs" | jq -r '.[]|select(.name=="deploy_production").id'); api POST "projects/$P/jobs/$j/play" >/dev/null
  for _ in $(seq 60); do s=$(api GET "projects/$P/jobs/$j" | jq -r .status); [ "$s" = success ] || [ "$s" = failed ] && break; sleep 3; done
  [ "$s" = success ] && ok "production" || { bad "production: $s"; api GET "projects/$P/jobs/$j/trace" | tail -15; }
  curl -sf -m 5 http://$IP:8000/health && echo
}
st_monitoring(){
  cd "$WORK/monitoring" && ./setup.sh && docker compose up -d --quiet-pull 2>/dev/null; sleep 40
  curl -s http://localhost:9090/api/v1/targets | jq -r '.data.activeTargets[] | "  \(.labels.job) \(.labels.app // "") \(.labels.env // "") \(.labels.instance): \(.health) \(.lastError)"'
}
st_incident(){
  sed -i 's/^failRate:.*/failRate: "0.3"/' "$WORK/shop/chart/values.yaml"
  id=$(push "feat: новая версия (с ошибкой)") && wait_pipe "$id"; st_production
  "$WORK/load.sh" http://$IP:8000 150 2 >/dev/null &
  for _ in $(seq 30); do curl -s http://localhost:9090/api/v1/alerts | jq -e '.data.alerts[]|select(.labels.alertname=="ShopHighErrorRate" and .state=="firing")' >/dev/null && break; sleep 5; done
  curl -s http://localhost:9090/api/v1/alerts | jq -r '.data.alerts[]|"  \(.labels.alertname) \(.labels.env): \(.state) \(.annotations.summary)"'
  docker compose -f "$WORK/monitoring/compose.yaml" logs --tail 3 alert-receiver
}
st_rollback(){
  helm history shop -n shop-production; helm rollback shop -n shop-production --wait >/dev/null && ok "откат" || bad "откат"
  helm history shop -n shop-production | tail -1
  cd "$WORK/shop" && git -c user.name=check -c user.email=check@lab revert --no-edit HEAD >/dev/null; git log --oneline | head -3
}
st_quiz(){
  Q=$IP:5050/root/shop/quiz:1.0
  docker build -q -t quiz:1.0 "$WORK/quiz" >/dev/null; docker tag quiz:1.0 $Q && docker push -q $Q >/dev/null || bad "push quiz"
  kubectl create ns quiz --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  DT=$(cat ~/.final-deploy-token)
  kubectl -n quiz create secret docker-registry quiz-registry --docker-server=$IP:5050 --docker-username="$(jq -r .u <<<"$DT")" --docker-password="$(jq -r .t <<<"$DT")" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl -n quiz get secret quiz-secrets >/dev/null 2>&1 || kubectl -n quiz create secret generic quiz-secrets --from-literal=db-password="$(openssl rand -hex 12)" --from-literal=admin-password=teacher-check >/dev/null
  cd "$WORK/quiz/k8s" && kustomize edit set image quiz=$IP:5050/root/shop/quiz:1.0 && kubectl apply -k . && kubectl -n quiz rollout status deploy/quiz --timeout=180s && ok quiz || bad quiz
  curl -sf -m 5 http://$IP:8002/ready && echo
}
st_tasks(){   # решения этапа 9: SOL=<папка instructor/final-lab>
  cp "$SOL"/chart/*.yaml "$WORK/shop/chart/templates/"; cp "$SOL/orders.yml" "$WORK/monitoring/rules/"
  curl -s -X POST http://localhost:9090/-/reload
  id=$(push "feat: PDB и резервная копия") && wait_pipe "$id" && ok "конвейер $id" || bad "конвейер"; st_production
  kubectl -n shop-production create job --from=cronjob/shop-backup backup-1 && kubectl -n shop-production wait --for=condition=complete job/backup-1 --timeout=90s && kubectl -n shop-production logs job/backup-1
  python3 "$SOL/infra.py" "$WORK/infra"
  export TF_VAR_host_ip=$IP
  if [ "${IP%.*}" = 192.168.56 ]; then cd "$WORK/infra/hyperv"; T=tofu; else cd "$WORK/infra/azure"; T=terraform; export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP; fi
  $T apply -auto-approve | tail -8
}
for s in "$@"; do echo "--- $s"; "st_$s"; done
exit $R
