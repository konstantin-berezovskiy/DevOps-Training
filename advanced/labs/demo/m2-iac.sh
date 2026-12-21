#!/usr/bin/env bash
# Демонстрация модуля 2 «Terraform и Ansible» (по ЛР 2). Terraform создаёт сеть и хранилище состояния
# в песочнице Azure ($LAB_RESOURCE_GROUP) и описывает серверы стенда; Ansible настраивает node1/node2
# (сайты nginx на портах 8081/8082, сайты базового курса не трогаются). Новые VM не создаются.
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 2. Terraform и Ansible"
STEPS=("Код: модули, for_each, проверки"
       "terraform test без облака"
       "apply: сеть, инвентарь + Ansible"
       "Балансировщик и третий веб-сервер (workstation)"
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
  run cat modules/network/main.tf templates/inventory.ini.tftpl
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
  say "Добавляем третий веб-сервер — саму рабочую VM; Ansible сам допишет её в upstream"
  run 'cat >> terraform.tfvars <<EOT
servers = {
  node1       = { address = "10.10.1.11", roles = ["web", "lb"] }
  node2       = { address = "10.10.1.12", roles = ["web"] }
  workstation = { address = "10.10.1.10", roles = ["web"] }
}
EOT
terraform plan | grep -E "inventory|Plan:"'

  run_watch 'terraform apply -var run_ansible=true -auto-approve | tail -15'
  run 'LB=$(terraform output -raw lb_url); for i in 1 2 3 4 5 6; do curl -s -D- -o /dev/null $LB | grep -i x-upstream; done'
}

step5() {
  cd "$DEMO_HOME/lab2/ansible" || return
  run 'grep -n "serial\|max_fail" site.yml'
  run 'ansible-playbook site.yml -e app_version=2.0 --limit web | grep -E "TASK|changed|PLAY RECAP" | tail -20'
  run 'ansible-playbook site.yml -e app_version=2.0 | tail -6'
  cd "$TF" || return
  say "Дрейф: меняем правило NSG вручную, Terraform это видит и возвращает"
  run 'az network nsg rule update -g $LAB_RESOURCE_GROUP --nsg-name $(terraform output -raw nsg_name) -n lb --destination-port-ranges 8082 9999 -o none'
  run 'terraform plan -refresh-only | tail -20'
  run 'terraform apply -auto-approve | tail -3'
}

step6() {
  cd "$DEMO_HOME/lab2/terraform/state" || return
  run 'terraform init >/dev/null && terraform apply -auto-approve -var resource_group_name=$LAB_RESOURCE_GROUP | tail -5'
  cd "$TF" || return
  run 'cat state.hcl && cp backend.tf.example backend.tf && cat backend.tf'
  run 'terraform init -migrate-state -force-copy -backend-config=state.hcl | tail -3'
  run 'terraform state list && ls -la terraform.tfstate* 2>/dev/null'
}

step7() {
  cd "$DEMO_HOME/lab2/ansible" && run 'ansible-playbook cleanup.yml | tail -4'
  cd "$TF" || return
  run_watch 'terraform destroy -auto-approve | tail -3'
  run 'rm -f backend.tf && terraform init -migrate-state -force-copy >/dev/null 2>&1; cd state && terraform destroy -auto-approve -var resource_group_name=$LAB_RESOURCE_GROUP | tail -2'
  run 'az resource list -g $LAB_RESOURCE_GROUP -o table'
}

demo_main "$@"
