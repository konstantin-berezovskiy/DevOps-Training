#!/usr/bin/env bash
# Прогон ЛР 3 на workstation. Запуск: bash lab3-check.sh <папка курса labs>
set -u   # без pipefail: curl | grep -q даёт SIGPIPE (код 23) у curl
L=${1:-$HOME/course/labs}; R=0; W=$HOME/labs/lab3-check
ok(){ echo "OK   $*"; }; bad(){ echo "FAIL $*"; R=1; }
t0=$(date +%s); step(){ echo "--- $* ($(( $(date +%s)-t0 )) c)"; }
rm -rf $W && cp -r "$L/lab3" $W && cd $W
ansible --version | head -1; ansible-galaxy collection list 2>/dev/null | grep -E "community.docker|community.general|ansible.posix"
step "0. интернет с узлов"
ansible lab -m ansible.builtin.uri -a "url=https://azure.archive.ubuntu.com/ubuntu/ status_code=200" >/dev/null && ok "узлы видят интернет" || bad "у узлов нет интернета"
step "1. ad-hoc"
ansible-inventory --graph
ansible all -m ping && ok ping || bad ping
ansible all -a "uptime" && ok command || bad command
ansible all -m setup -a "filter=ansible_distribution*" | grep -q Ubuntu && ok facts || bad facts
ansible web -b -m apt -a "name=tree state=present update_cache=true" | grep -q -E "CHANGED|SUCCESS" && ok "apt ad-hoc" || bad "apt ad-hoc"
ansible web -b -m apt -a "name=tree state=present" | grep -q SUCCESS && ok "идемпотентность ad-hoc" || bad "идемпотентность ad-hoc"
step "2. base.yml"
s=$(date +%s); ansible-playbook base.yml > base1.log 2>&1 && ok "base.yml $(( $(date +%s)-s )) c" || { bad base.yml; tail -30 base1.log; }
ansible-playbook base.yml > base2.log 2>&1; grep -E "changed=0 .*failed=0" base2.log | wc -l | grep -q 2 && ok "base.yml повторно changed=0" || { bad "повтор base.yml"; tail -8 base2.log; }
ssh node1 cat /etc/motd | grep -q "Узел:   node1" && ok motd || bad motd
step "3. web.yml без прокси"
ansible-playbook web.yml -e eshop_proxy=false > web1.log 2>&1 && ok web.yml || { bad web.yml; tail -30 web1.log; }
grep -q "RUNNING HANDLER \[Перезагрузить nginx\]" web1.log && ok handler || echo "WARN handler не вызывался (конфиг уже был)"
curl -s node1 | grep -q "Узел: <b>node1</b>" && ok "страница node1" || bad "страница node1"
ansible-playbook web.yml -e eshop_proxy=false --check --diff > web2.log 2>&1; grep -q "changed=0" web2.log && ok "check mode changed=0" || bad "check mode"
step "4. роли docker + eshop"
s=$(date +%s); docker save eshopweb:1.0 | gzip -1 > files/eshopweb.tar.gz && ok "docker save $(du -h files/eshopweb.tar.gz | cut -f1) $(( $(date +%s)-s )) c" || bad "docker save"
s=$(date +%s); ansible-playbook site.yml > site1.log 2>&1 && ok "site.yml $(( $(date +%s)-s )) c" || { bad site.yml; tail -40 site1.log; }
[ "$(curl -s -o /dev/null -w "%{http_code}" http://node2:5106/)" = 200 ] && ok "eShop на node2:5106" || bad "eShop node2"
[ "$(curl -s -o /dev/null -w "%{http_code}" http://node1:8080/)" = 200 ] && ok "прокси node1:8080" || bad "прокси node1:8080"
grep -qi "eShop\|Catalog" <<<"$(curl -s http://node1:8080/)" && ok "через прокси отдаётся витрина" || bad "контент прокси"
s=$(date +%s); ansible-playbook site.yml > site2.log 2>&1; tail -4 site2.log; [ "$(grep failed=0 site2.log | grep -vc changed=0)" = 0 ] && ok "site.yml повторно changed=0 ($(( $(date +%s)-s )) c)" || bad "повтор site.yml не идемпотентен"
ssh -f -N -L 0.0.0.0:8081:localhost:8080 node1 && sleep 1 && [ "$(curl -s -o /dev/null -w "%{http_code}" localhost:8081/)" = 200 ] && ok "ssh -L проброс" || bad "ssh -L"
pkill -f "8081:localhost:8080"
step "доп. vault"
echo 'секрет-123' > /tmp/vpass; ansible-vault encrypt_string --vault-password-file /tmp/vpass 'P@ss' --name db_password > vault.yml && ok vault || bad vault
ansible localhost -m debug -a "var=db_password" -e @vault.yml --vault-password-file /tmp/vpass | grep -q "P@ss" && ok "vault расшифрован" || bad "vault decrypt"
echo "=== ЛР 3: $([ $R = 0 ] && echo ВСЁ OK || echo ЕСТЬ ОШИБКИ), $(( $(date +%s)-t0 )) c"
exit $R
