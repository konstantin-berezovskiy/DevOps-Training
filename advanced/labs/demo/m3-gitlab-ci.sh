#!/usr/bin/env bash
# Демонстрация модуля 3 «GitLab CI/CD» (по ЛР 3). GitLab CE в Docker на рабочей VM, staging — node1, production — node2.
# Первый запуск GitLab — 4-6 минут: выполните шаг 1 до начала занятия.
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 3. GitLab CI/CD"
STEPS=("GitLab в Docker: запуск и вход"
       "Проект «Каталог» и Runner"
       "Конвейер: lint, test, build, deploy"
       "Ручная выкатка в production"
       "Сломанный тест и откат"
       "Остановка GitLab")

GL="$DEMO_HOME/lab3"
step1() {
  workdir lab3; cp -rf "$COURSE_LABS/lab3/." .
  run cat gitlab/compose.yaml
  run_watch ./gitlab/gitlab-up.sh
  run 'docker compose -f gitlab/compose.yaml ps'
  browser 8929
  say "Вход: root / $(cat ~/.gitlab-root-password)"
}

step2() {
  say "Проект, переменная SSH_PRIVATE_KEY (File), раннер, push — так же, как делает проверочный скрипт ЛР 3"
  run 'sed -n "1,40p" $COURSE_LABS/check/lab3-check.sh'
  say "В интерфейсе: Settings → CI/CD → Variables и Runners; Deploy → Container registry"
  browser 8929 /root/catalog-check
  run 'docker exec gitlab-runner gitlab-runner list 2>&1 | tail -3'
}

step3() {
  run cat "$COURSE_LABS/lab3/solution/.gitlab-ci.yml"
  run cat "$COURSE_LABS/lab3/solution/deploy.sh"
  say "Проверочный скрипт создаёт проект, раннер, переменные и запускает конвейер — следим в интерфейсе"
  run_watch bash "$COURSE_LABS/check/lab3-check.sh" "$COURSE_LABS"
  run 'for h in node1 node2; do curl -s $h:8000/health; echo; done'
}

step4() {
  say "Pipelines → deploy_production (manual) ▶; Operate → Environments — история выкаток"
  browser 8929 /root/catalog-check/-/environments
  run "ssh node2 \"docker ps --format '{{.Names}}  {{.Image}}  {{.Status}}'\""
}

step5() {
  workdir lab3/break; rm -rf catalog
  run 'git clone -q http://root:$(cat ~/.gitlab-check-token)@localhost:8929/root/catalog-check.git catalog'
  cd catalog || return
  run git log --oneline -3
  say "Ломаем тест: конвейер остановится на test, staging не изменится"
  run "sed -i 's/== 200/== 201/' tests/test_app.py && git -c user.name=demo -c user.email=demo@example.com commit -qam 'test: сломанная проверка' && git push -q"
  browser 8929 /root/catalog-check/-/pipelines
  run 'curl -s node1:8000/health; echo'
  say "Откат: git revert и новый конвейер (или Re-deploy в Environments)"
  run 'git revert --no-edit HEAD >/dev/null && git push -q && git log --oneline -3'
}

step6() {
  cd "$GL/gitlab" 2>/dev/null || return
  say "GitLab занимает 4-5 ГБ: перед модулем 4 останавливаем (данные сохраняются)"
  run docker compose stop
  run free -h
}

demo_main "$@"
