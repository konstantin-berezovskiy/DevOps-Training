#!/usr/bin/env bash
# Демонстрация модуля 2 «Terraform и Ansible» (по ЛР 2). Ресурсы создаются в песочнице Azure
# ($LAB_RESOURCE_GROUP) в регионе Germany West Central. Шаг 3 занимает 4-6 минут.
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 2. Terraform и Ansible"
STEPS=("Код: модули, for_each, проверки"
       "terraform test без облака"
       "apply: серверы + Ansible"
       "Балансировщик и масштабирование до web3"
       "Rolling update и дрейф"
       "Удалённое состояние в Azure Storage"
       "Очистка: destroy")

TF="$DEMO_HOME/lab2/terraform"
step1() {
  workdir lab2; cp -rf "$COURSE_LABS/lab2/." .
  cd terraform || return
  run 'tree -I ".terraform*" ..'
  run cat variables.tf
  run 'sed -n "1,60p" main.tf'
  run cat modules/linux-vm/main.tf
  run 'cat > terraform.tfvars <<EOT
resource_group_name = "$LAB_RESOURCE_GROUP"
prefix              = "demo"
allowed_cidr        = "$(curl -s ifconfig.me)/32"
EOT
cat terraform.tfvars'
  run 'terraform init -upgrade >/dev/null && terraform validate && terraform fmt -check -recursive && echo fmt OK'
}

step2() {
  cd "$TF" || return
  run cat tests/servers.tftest.hcl
  run terraform test
}

step3() {
  cd "$TF" || return
  run 'terraform plan -out tf.plan | tail -25'
  run_watch 'terraform apply -var run_ansible=true -auto-approve | tail -30'
  run terraform output
  run cat ../ansible/inventory.ini
}

step4() {
  cd "$TF" || return
  run 'LB=$(terraform output -raw lb_url); for i in 1 2 3 4; do curl -s -D- -o /dev/null $LB | grep -i x-upstream; done'
  run cat ../ansible/roles/lb/templates/lb.conf.j2
  say "Добавляем web3 — одна строка; Ansible сам допишет его в upstream"
  run "sed -i 's/web2 = { role = \"web\" }/web2 = { role = \"web\" }\n    web3 = { role = \"web\" }/' variables.tf && grep -n web3 variables.tf"
  run_watch 'terraform apply -var run_ansible=true -auto-approve | tail -15'
  run 'LB=$(terraform output -raw lb_url); for i in 1 2 3 4 5 6; do curl -s -D- -o /dev/null $LB | grep -i x-upstream; done'
}

step5() {
  cd "$DEMO_HOME/lab2/ansible" || return
  run 'grep -n "serial\|max_fail" site.yml'
  run 'ansible-playbook site.yml -e app_version=2.0 --limit web | grep -E "TASK|changed|PLAY RECAP" | tail -20'
  run 'ansible-playbook site.yml -e app_version=2.0 | tail -6'
  cd "$TF" || return
  say "Дрейф: меняем тег VM вручную, Terraform это видит"
  run 'az vm update -g $LAB_RESOURCE_GROUP -n $(az vm list -g $LAB_RESOURCE_GROUP --query "[?contains(name,\"demo\")]|[0].name" -o tsv) --set tags.owner=manual -o none'
  run 'terraform plan -refresh-only | tail -20'
  run 'terraform apply -auto-approve | tail -3'
}

step6() {
  cd "$DEMO_HOME/lab2/terraform/state" || return
  run 'terraform init >/dev/null && terraform apply -auto-approve -var resource_group_name=$LAB_RESOURCE_GROUP | tail -5'
  cd "$TF" || return
  run 'cat ../state.hcl && cp backend.tf.example backend.tf && cat backend.tf'
  run 'terraform init -migrate-state -force-copy -backend-config=../state.hcl | tail -3'
  run 'terraform state list && ls -la terraform.tfstate* 2>/dev/null'
}

step7() {
  cd "$TF" || return
  run_watch 'terraform destroy -auto-approve | tail -3'
  run 'rm -f backend.tf && terraform init -migrate-state -force-copy >/dev/null 2>&1; cd state && terraform destroy -auto-approve -var resource_group_name=$LAB_RESOURCE_GROUP | tail -2'
  run 'az resource list -g $LAB_RESOURCE_GROUP -o table'
}

demo_main "$@"
