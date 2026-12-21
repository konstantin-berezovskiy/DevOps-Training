#!/usr/bin/env bash
# Прогон ЛР 3 на workstation через API GitLab (для преподавателя). GitLab должен быть запущен (gitlab-up.sh).
#   bash lab3-check.sh [<папка курса advanced/labs>]
set -u
L=${1:-$HOME/course/advanced/labs}; R=0
ok(){ echo "OK   $*"; }; bad(){ echo "FAIL $*"; R=1; }
t0=$(date +%s); step(){ echo "--- $* ($(( $(date +%s)-t0 )) c)"; }
IP=$(hostname -I | awk '{print $1}'); GL=http://$IP:8929; API=$GL/api/v4
step "0. токен администратора"
TOKEN_FILE=$HOME/.gitlab-check-token
if [ ! -s "$TOKEN_FILE" ]; then
  T="glpat-check$(openssl rand -hex 10)"
  docker exec gitlab gitlab-rails runner "u=User.find_by_username('root'); t=u.personal_access_tokens.create!(name:'lab3-check', scopes:[:api,:write_repository,:create_runner], expires_at: 30.days.from_now); t.set_token('$T'); t.save!" \
    && echo "$T" > "$TOKEN_FILE" && chmod 600 "$TOKEN_FILE"
fi
TOKEN=$(cat "$TOKEN_FILE"); H="PRIVATE-TOKEN: $TOKEN"
curl -sf -H "$H" $API/user | jq -r .username | grep -q root && ok "API: root" || { bad "токен API"; exit 1; }

step "1. проект catalog-check"
PID=$(curl -sf -H "$H" "$API/projects/root%2Fcatalog-check" | jq -r .id)
[ -n "$PID" ] && [ "$PID" != null ] || PID=$(curl -sf -H "$H" -X POST $API/projects -d name=catalog-check -d visibility=private | jq -r .id)
curl -s -H "$H" -X DELETE "$API/projects/$PID/variables/SSH_PRIVATE_KEY" >/dev/null
[ "$PID" != null ] && ok "проект $PID" || bad "создание проекта"
jq -n --rawfile v ~/.ssh/id_ed25519 '{key:"SSH_PRIVATE_KEY", variable_type:"file", value:$v}' \
  | curl -sf -H "$H" -H "Content-Type: application/json" -X POST "$API/projects/$PID/variables" -d @- >/dev/null \
  && ok "переменная SSH_PRIVATE_KEY" || bad "переменная"

step "2. раннер"
if ! docker exec gitlab-runner gitlab-runner list 2>&1 | grep -q "Executor"; then
  RT=$(curl -sf -H "$H" -X POST $API/user/runners -d runner_type=instance_type -d run_untagged=true -d "description=check" | jq -r .token)
  bash "$L/lab3/gitlab/gitlab-up.sh" register "$RT" >/dev/null && ok "раннер зарегистрирован" || bad "регистрация раннера"
else ok "раннер уже есть"; fi

step "3. push приложения и конвейера"
W=$(mktemp -d); cp -r "$L/app/." "$W"; cp "$L/lab3/solution/.gitlab-ci.yml" "$L/lab3/solution/deploy.sh" "$W"; cd "$W"
curl -s -H "$H" -X DELETE "$API/projects/$PID/protected_branches/main" >/dev/null   # повторный прогон: разрешить push -f
git init -q -b main && git add . && git -c user.name=check -c user.email=check@lab commit -qm "feat: каталог и конвейер"
git push -qf "http://root:$TOKEN@$IP:8929/root/catalog-check.git" main && ok push || bad push

step "4. конвейер"
sleep 5
wait_pipeline(){ for i in $(seq 1 60); do st=$(curl -sf -H "$H" "$API/projects/$PID/pipelines?ref=main" | jq -r '.[0].status'); case $st in success|failed|canceled|manual) echo $st; return;; esac; sleep 10; done; echo timeout; }
ST=$(wait_pipeline); PL=$(curl -sf -H "$H" "$API/projects/$PID/pipelines?ref=main" | jq -r '.[0].id')
curl -sf -H "$H" "$API/projects/$PID/pipelines/$PL/jobs?per_page=50" | jq -r '.[] | "  \(.stage)/\(.name): \(.status) \(.duration // 0 | floor)s"'
[ "$ST" = manual ] || [ "$ST" = success ] && ok "конвейер $PL: $ST" || bad "конвейер $PL: $ST"
curl -sf -H "$H" "$API/projects/$PID/pipelines/$PL/test_report" | jq -r '"  тесты: \(.total_count), успешно \(.success_count)"'
curl -s -m 5 http://10.10.1.11:8000/health | grep -q '"env":"staging"' && ok "staging на node1:8000" || bad "staging"

step "5. ручное развёртывание в production"
JOB=$(curl -sf -H "$H" "$API/projects/$PID/pipelines/$PL/jobs" | jq -r '.[] | select(.name=="deploy_production") | .id')
curl -sf -H "$H" -X POST "$API/projects/$PID/jobs/$JOB/play" >/dev/null
for i in $(seq 1 30); do s=$(curl -sf -H "$H" "$API/projects/$PID/jobs/$JOB" | jq -r .status); [ "$s" = success ] || [ "$s" = failed ] && break; sleep 5; done
[ "$s" = success ] && ok "deploy_production" || bad "deploy_production: $s"
curl -s -m 5 http://10.10.1.12:8000/health | grep -q '"env":"production"' && ok "production на node2:8000" || bad "production"
curl -sf -H "$H" "$API/projects/$PID/environments" | jq -r '.[] | "  окружение \(.name): \(.state)"'
curl -sf -H "$H" "$API/projects/$PID/registry/repositories?tags=true" | jq -r '.[].tags[]?.location' | head -3
rm -rf "$W"
echo "=== ЛР 3: $([ $R = 0 ] && echo ВСЁ OK || echo ЕСТЬ ОШИБКИ), $(( $(date +%s)-t0 )) c"
exit $R
