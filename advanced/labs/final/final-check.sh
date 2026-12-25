#!/usr/bin/env bash
# Самопроверка итоговой работы: 100 баллов. Ничего не меняет на стенде, кроме одного заказа в staging.
#   ./final-check.sh             все этапы
#   ./final-check.sh 3 4         только этапы 3 и 4
#   WORK=~/final ./final-check.sh     каталог с вашей работой (по умолчанию каталог скрипта)
set -u
WORK=${WORK:-$(cd "$(dirname "$0")" && pwd)}
export KUBECONFIG=${KUBECONFIG_FINAL:-$HOME/.kube/final}
IP=$(hostname -I | awk '{print $1}')
NET=${IP%.*}
if [ "${NET}" = 192.168.56 ]; then INFRA=$WORK/infra/hyperv; TF=tofu; else INFRA=$WORK/infra/azure; TF=terraform; fi
export TF_VAR_host_ip=$IP
export TF_VAR_resource_group_name=${TF_VAR_resource_group_name:-${LAB_RESOURCE_GROUP:-}}
STAGES=${*:-1 2 3 4 5 6 7 8 9}
SUM=0; MAX=0; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
K="kubectl --request-timeout=10s"
want() { [[ " $STAGES " == *" $1 "* ]]; }
# t <баллы> <что проверяется> <команда>
t() { local p=$1 n=$2; shift 2; MAX=$((MAX + p))
  if eval "$*" >"$T/out" 2>&1; then SUM=$((SUM + p)); printf '  \e[32m+%-2s\e[0m %s\n' "$p" "$n"; else printf '  \e[31m 0\e[0m %s (из %s)\n' "$n" "$p"; tail -n 3 "$T/out" | cut -c1-160 | sed 's/^/       | /'; fi; }
prom() { curl -sf -m 10 --data-urlencode "query=$1" http://localhost:9090/api/v1/query | jq -e '.data.result | length > 0'; }
helm_ok() { [ "$(helm status shop -n "$1" -o json 2>/dev/null | jq -r .info.status)" = deployed ]; }

if want 1; then echo "1. Docker и Compose (8)"
  t 3 "образы shop-backend:1.0 и shop-web:1.0 собраны" 'docker image inspect shop-backend:1.0 shop-web:1.0'
  t 2 "образ backend запускается не от root" '[ "$(docker image inspect -f "{{.Config.User}}" shop-backend:1.0)" = 65534:65534 ]'
  t 3 "образ backend меньше 300 МБ, тесты в него не попали" '[ "$(docker image inspect -f "{{.Size}}" shop-backend:1.0)" -lt 300000000 ] && ! docker run --rm shop-backend:1.0 ls tests'
fi
if want 2; then echo "2. Terraform или OpenTofu (10)"
  t 4 "состояние хранится удалённо" '[ -s "$INFRA/state.hcl" ] && [ ! -s "$INFRA/terraform.tfstate" ] && $TF -chdir="$INFRA" state list | grep -q module.gateway'
  t 3 "план не показывает изменений" '$TF -chdir="$INFRA" plan -input=false -detailed-exitcode'
  t 3 "шлюз работает, инвентарь создан" '[ "$(docker inspect -f "{{.State.Running}}" final-gateway)" = true ] && grep -q "^\[control\]" "$WORK/ansible/inventory.ini"'
fi
if want 3; then echo "3. Ansible и кластер (12)"
  t 4 "два узла Ready" '[ "$($K get nodes --no-headers | grep -cw Ready)" -ge 2 ]'
  t 2 "есть класс хранилища по умолчанию" '$K get sc | grep -q "(default)"'
  t 2 "узлы доверяют реестру GitLab" 'ssh -o BatchMode=yes node2 test -s /etc/containerd/certs.d/$IP:5050/hosts.toml'
  t 4 "повторный запуск плейбука ничего не меняет" 'cd "$WORK/ansible" && ansible-playbook site.yml >"$T/play" 2>&1 && ! awk "/^TASK/{t=\$0} /^(changed|fatal)/{print t; print; e=1} END{exit !e}" "$T/play"'
fi
if want 4; then echo "4. Helm и Kubernetes (8)"
  t 3 "релиз shop в shop-production развёрнут" 'helm_ok shop-production'
  t 2 "не меньше двух готовых подов API" '[ "$($K -n shop-production get deploy shop-api -o jsonpath="{.status.readyReplicas}")" -ge 2 ]'
  t 3 "«Магазин» отвечает через шлюз" 'curl -sf -m 5 http://$IP:8000/ready && curl -sf -m 5 http://$IP:8000/health | grep -q "\"env\":\"production\""'
fi
if want 5; then echo "5. GitLab CI/CD (14)"
  t 3 "GitLab и раннер работают" 'curl -sf -m 10 -o /dev/null http://$IP:8929/users/sign_in && docker exec gitlab-runner gitlab-runner list 2>&1 | grep -q Executor'
  t 4 "staging развёрнут конвейером (тег образа — хеш коммита)" 'helm_ok shop-staging && $K -n shop-staging get deploy shop-api -o jsonpath="{.spec.template.spec.containers[0].image}" | grep -Eq ":[0-9a-f]{8}$"'
  t 4 "production развёрнут конвейером" '$K -n shop-production get deploy shop-api -o jsonpath="{.spec.template.spec.containers[0].image}" | grep -Eq ":[0-9a-f]{8}$"'
  t 3 "заказ в staging обрабатывается" 'id=$(curl -sf -m 5 -H "Content-Type: application/json" -d "{\"item_id\":1,\"qty\":1}" http://$IP:8001/api/orders | jq -e .id) && sleep 3 && curl -sf http://$IP:8001/api/orders | jq -e ".[] | select(.id==$id and .status==\"done\")"'
fi
if want 6; then echo "6. Prometheus и Grafana (10)"
  t 3 "метрики узлов собираются" '[ "$(curl -sf -m 10 --data-urlencode "query=count(up{job=\"node\"}==1)" http://localhost:9090/api/v1/query | jq -r ".data.result[0].value[1]")" -ge 2 ]'
  t 4 "метрики API из staging и production собираются" 'prom "up{job=\"pods\",app=\"api\",env=\"production\"}==1" && prom "up{job=\"pods\",app=\"api\",env=\"staging\"}==1"'
  t 3 "дашборд «Итоговая работа» есть в Grafana" 'curl -sf -m 10 -u "admin:${GRAFANA_PASSWORD:-devops}" http://localhost:3000/api/dashboards/uid/final'
fi
if want 7; then echo "7. Сбой и откат (8)"
  t 4 "алерт ShopHighErrorRate срабатывал" 'prom "max_over_time(ALERTS{alertname=\"ShopHighErrorRate\",alertstate=\"firing\"}[1d])"'
  t 4 "в истории production есть откат, ошибок сейчас нет" 'helm history shop -n shop-production | grep -qi "rollback to" && for i in $(seq 20); do curl -sf -m 5 -o /dev/null http://$IP:8000/api/items || exit 1; done'
fi
if want 8; then echo "8. Приложение «Итоговый тест» (10)"
  t 4 "тест и его база работают" '[ "$($K -n quiz get deploy quiz -o jsonpath="{.status.readyReplicas}")" -ge 1 ] && [ "$($K -n quiz get sts quiz-db -o jsonpath="{.status.readyReplicas}")" = 1 ]'
  t 3 "страница теста открывается через шлюз, вопросов 30" 'curl -sf -m 5 http://$IP:8002/ | grep -q "Вопросов: 30" && curl -sf http://$IP:8002/ready'
  t 3 "страница преподавателя закрыта паролем" '[ "$(curl -s -m 5 -o /dev/null -w "%{http_code}" http://$IP:8002/admin)" = 401 ]'
fi
if want 9; then echo "9. Самостоятельные задания (20)"
  t 5 "А. шлюз открывает Grafana на порту 8003" 'curl -sfL -m 5 http://$IP:8003/login | grep -qi grafana && $TF -chdir="$INFRA" plan -input=false -detailed-exitcode'
  t 5 "Б. PodDisruptionBudget для API создан чартом" '$K -n shop-production get pdb -o json | jq -e ".items[] | select(.metadata.labels[\"app.kubernetes.io/managed-by\"]==\"Helm\" and .spec.selector.matchLabels.app==\"api\" and .status.disruptionsAllowed>=1)"'
  t 5 "В. CronJob сохраняет копию базы на том" 'j=$($K -n shop-production get cronjob -o json) && jq -e ".items[] | select((.spec.jobTemplate|tostring|contains(\"pg_dump\")) and (.spec.jobTemplate|tostring|contains(\"persistentVolumeClaim\")) and .status.lastSuccessfulTime!=null)" <<<"$j"'
  t 5 "Г. оповещение об очереди заказов загружено в Prometheus" 'curl -sf -m 10 http://localhost:9090/api/v1/rules?type=alert | jq -e ".data.groups[].rules[] | select((.query|contains(\"shop_queue_length\")) and .health==\"ok\")"'
fi
echo; echo "Итого: $SUM из $MAX"
