#!/usr/bin/env bash
# Демонстрация модуля 3 «Ansible» (по ЛР 3). Узлы node1 (web) и node2 (app) стенда.
# Для шага 5 нужен образ eshopweb:1.0 (шаг 5 модуля 1).
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 3. Ansible"
STEPS=("Инвентарь и проверка связи"
       "Ad-hoc команды и идемпотентность"
       "Плейбук base.yml: базовая настройка узлов"
       "Шаблоны и обработчики: nginx, --check --diff"
       "Роли docker и eshop: приложение на узле"
       "Очистка")

step1() {
  workdir lab3
  cp -rf "$COURSE_LABS/lab3/." .
  run cat ansible.cfg inventory.ini
  run ansible-inventory --graph
  run ansible-inventory --host node2
  run ansible all -m ping
}

step2() {
  cd "$DEMO_HOME/lab3" || return
  run ansible all -a uptime
  run 'ansible all -m shell -a "df -h / | tail -1"'
  run 'ansible web -m setup -a "filter=ansible_distribution*"'
  say "Модуль apt: второй запуск ничего не меняет (SUCCESS вместо CHANGED)"
  run ansible web -b -m apt -a '"name=tree state=present update_cache=true"'
  run ansible web -b -m apt -a '"name=tree state=present"'
  say "command не идемпотентен — CHANGED при каждом запуске"
  run ansible web -a '"touch /tmp/marker"'
  run ansible web -m file -a '"path=/tmp/marker state=touch modification_time=preserve access_time=preserve"'
}

step3() {
  cd "$DEMO_HOME/lab3" || return
  run cat group_vars/all.yml
  run cat base.yml
  run cat templates/motd.j2
  run ansible-playbook base.yml --syntax-check
  run ansible-playbook base.yml
  say "Повторный запуск: changed=0"
  run 'ansible-playbook base.yml | tail -4'
  run ssh node1 cat /etc/motd
}

step4() {
  cd "$DEMO_HOME/lab3" || return
  run cat web.yml
  run cat templates/nginx-site.conf.j2
  run ansible-playbook web.yml -e eshop_proxy=false
  run 'curl -s node1 | grep -E "<h1>|Узел:"'
  say "Режим проверки: показывает, что изменится, но ничего не меняет"
  run ansible-playbook web.yml -e eshop_proxy=false --check --diff -e "\"nginx_site_title='Новый заголовок'\""
  run 'curl -s node1 | grep "<h1>"'
}

step5() {
  cd "$DEMO_HOME/lab3" || return
  require_image eshopweb:1.0 "Выполните шаг 5 модуля 1 (./m1-docker.sh 5)" || return
  run tree roles
  run cat roles/eshop/tasks/main.yml
  [ -f files/eshopweb.tar.gz ] || run 'docker save eshopweb:1.0 | gzip -1 > files/eshopweb.tar.gz && ls -lh files/'
  say "Первый запуск 3–5 минут: Docker на node2 и копирование образа"
  run ansible-playbook site.yml
  run 'curl -s -o /dev/null -w "node2:5106 → %{http_code}\n" http://node2:5106/; curl -s -o /dev/null -w "node1:8080 → %{http_code}\n" http://node1:8080/'
  say "Браузер: проброс порта 8080 стенда на прокси node1"
  run 'pkill -f "0.0.0.0:8080:localhost:8080"; ssh -f -N -L 0.0.0.0:8080:localhost:8080 node1'
  browser 8080
  run 'ansible-playbook site.yml | tail -4'
}

step6() {
  cd "$DEMO_HOME/lab3" || return
  run 'pkill -f "0.0.0.0:8080:localhost:8080"; true'
  run ansible app -b -m community.docker.docker_container -a '"name=eshop-web state=absent"'
  run 'rm -f files/eshopweb.tar.gz'
}

demo_main "$@"
