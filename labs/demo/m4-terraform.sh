#!/usr/bin/env bash
# Демонстрация модуля 4 «Terraform» (по ЛР 4). Ресурсы создаются в песочнице $LAB_RESOURCE_GROUP
# от имени управляемого удостоверения стенда. Шаг 4 создаёт VM и реестр (~3 минуты);
# не забудьте шаг 6 (destroy) в конце. VM занимает 2 vCPU в регионе группы-песочницы:
# при нехватке квоты apply завершится ошибкой OperationNotAllowed (сеть и реестр при этом создаются).
source "$(dirname "$0")/demo-lib.sh"
TITLE="Модуль 4. Terraform"
STEPS=("Вход в Azure и подготовка конфигурации"
       "Цикл init → plan → apply, состояние"
       "Проверки переменных, outputs, консоль выражений"
       "VM, реестр, модуль и блоки moved"
       "Дрейф: ручное изменение и возврат к конфигурации"
       "Удаление: terraform destroy")

export TF_VAR_resource_group_name="${LAB_RESOURCE_GROUP:-}"
export TF_IN_AUTOMATION=1

step1() {
  workdir lab4
  run 'env | grep -E "LAB_RESOURCE_GROUP|ARM_"'
  run az login --identity -o none
  run az group show -n '$LAB_RESOURCE_GROUP' -o table
  run terraform version
  say "Первая версия: только сеть (stage1)"
  rm -rf modules templates moved.tf
  cp -f "$COURSE_LABS/lab4/versions.tf" "$COURSE_LABS/lab4/variables.tf" "$COURSE_LABS/lab4/stage1/"*.tf .
  printf 'prefix       = "demo"\nallowed_cidr = "%s/32"\n' "$(public_ip)" > terraform.tfvars
  run ls
  run cat terraform.tfvars
  run cat main.tf
}

step2() {
  cd "$DEMO_HOME/lab4" || return
  run terraform init
  run 'terraform fmt; terraform validate'
  run terraform plan -out=tfplan
  run terraform apply tfplan
  run terraform state list
  run terraform state show azurerm_virtual_network.this
  run az resource list -g '$LAB_RESOURCE_GROUP' -o table
}

step3() {
  cd "$DEMO_HOME/lab4" || return
  say "Проверка значения переменной (validation) — ошибка с понятным сообщением"
  run terraform plan -var prefix=BAD_PREFIX
  run 'terraform output; terraform output -raw vnet_name; echo'
  say "Консоль выражений"
  run "echo 'cidrsubnet(var.address_space, 8, 2)' | terraform console"
  run "echo 'upper(local.name)' | terraform console"
  run "echo '[for p in [22, 80, 443] : \"allow-\${p}\"]' | terraform console"
}

step4() {
  cd "$DEMO_HOME/lab4" || return
  say "Итоговая конфигурация: сеть в модуле, VM с cloud-init и реестр"
  cp -rf "$COURSE_LABS/lab4/"{main.tf,moved.tf,outputs.tf,modules,templates} .
  run cat moved.tf
  run 'tree modules templates'
  [ -f ~/.ssh/id_ed25519.pub ] || ssh-keygen -q -t ed25519 -N '' -f ~/.ssh/id_ed25519
  run terraform init
  say "В плане: ресурсы сети перемещаются (has moved to), а не пересоздаются"
  run terraform plan -out=tfplan
  run terraform apply tfplan
  run terraform output
  run 'sleep 30; curl -s -m 10 $(terraform output -raw web_url) | head -5'
  run '$(terraform output -raw ssh_command) -o StrictHostKeyChecking=accept-new hostname'
}

step5() {
  cd "$DEMO_HOME/lab4" || return
  VNET=$(az network vnet list -g "$LAB_RESOURCE_GROUP" --query "[?starts_with(name,'demo-')].name" -o tsv)
  say "Меняем тег сети вручную, мимо Terraform"
  run az network vnet update -g '$LAB_RESOURCE_GROUP' -n "$VNET" --set tags.owner=manual -o none
  run terraform plan
  run terraform apply -auto-approve
  run terraform plan
}

step6() {
  cd "$DEMO_HOME/lab4" || return
  run terraform plan -destroy
  run terraform destroy -auto-approve
  run az resource list -g '$LAB_RESOURCE_GROUP' -o table
}

demo_main "$@"
