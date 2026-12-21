# ЛР 2. Инфраструктура как код: Terraform создаёт серверы, Ansible их настраивает

**Время:** 5 академических часов · **Стенд:** `workstation`, песочница Azure (`$LAB_RESOURCE_GROUP`) · **Модуль:** 2. Инфраструктура как код

## Цели

После выполнения работы вы сможете:

- описывать инфраструктуру модулями Terraform с `for_each`, динамическими блоками, проверками (`validation`, `precondition`, `check`);
- хранить состояние удалённо с блокировкой и работать с ним командами `terraform state`, `import`, `moved`;
- обнаруживать дрейф конфигурации и тестировать конфигурацию командой `terraform test`;
- генерировать инвентарь Ansible из Terraform и настраивать серверы ролями;
- выполнять последовательное обновление (rolling update) серверов за балансировщиком;
- связать Terraform и Ansible в один процесс развёртывания.

## Схема работы

```text
 workstation                              Azure: группа $LAB_RESOURCE_GROUP, регион germanywestcentral
 ┌───────────────────────┐   API Azure    ┌──────────────────────────────────────────────────────┐
 │ terraform/  ──────────┼──────────────► │ VNet 10.50.0.0/16, NSG (22, 80 — только с вашего IP) │
 │   └ inventory.ini ──┐ │                │   lb    (nginx, балансировщик)  ──►  web1, web2       │
 │ ansible/  ◄─────────┘ │   SSH          │   web1, web2 (nginx, страница сервера)               │
 │   site.yml ───────────┼──────────────► │ Storage: tfstate (состояние Terraform)               │
 └───────────────────────┘                └──────────────────────────────────────────────────────┘
```

Рабочая VM входит в Azure через **управляемое удостоверение** (`ARM_USE_MSI=true`): у него роль Contributor только на вашу группу-песочницу.

!!! info "Почему другой регион"
    Квота vCPU в подписке считается по регионам. Стенды курса занимают West Europe и North Europe, поэтому VM этой работы создаются в Germany West Central (переменная `location`). Группа ресурсов при этом может находиться в другом регионе — это допустимо.

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка | 10 мин |
| 1 | Модули и for_each: сеть и серверы | 45 мин |
| 2 | Ansible: роли common, web, lb | 45 мин |
| 3 | Масштабирование и rolling update | 30 мин |
| 4 | Состояние: удалённый backend, блокировка, state, import, moved, дрейф | 50 мин |
| 5 | Интеграция: Terraform запускает Ansible | 20 мин |
| 6 | Тесты конфигурации: terraform test | 15 мин |
| 7 | Удаление ресурсов | 10 мин |

Эталонное решение — `~/course/advanced/labs/lab2`.

---

## Задание 0. Подготовка

```bash
mkdir -p ~/advanced && cp -r ~/course/advanced/labs/lab2 ~/advanced/
cd ~/advanced/lab2 && tree -a -I .terraform
echo $LAB_RESOURCE_GROUP $ARM_USE_MSI
az login --identity --output none && az group show -n $LAB_RESOURCE_GROUP --query "{name:name, location:location}" -o table
terraform version
```

Внешний адрес, с которого рабочая VM выходит в интернет (через NAT Gateway стенда) — именно его нужно разрешить в NSG:

```bash
curl -s ifconfig.me; echo
```

!!! success "Проверка задания 0"
    `az group show` выводит вашу группу, `terraform version` — версию 1.10 или новее.

---

## Задание 1. Модули и for_each: сеть и серверы

### 1.1. Структура конфигурации

```bash
cd ~/advanced/lab2/terraform
cat versions.tf variables.tf
cat main.tf
cat modules/network/main.tf
cat modules/linux-vm/main.tf
```

Обратите внимание:

- `variable "servers"` — карта объектов с `optional()` и проверкой `validation`;
- `module "vm"` с `for_each = var.servers` — один вызов модуля на каждый сервер, адреса `module.vm["web1"]`;
- `dynamic "security_rule"` в модуле сети — правило NSG на каждый элемент `var.rules`;
- `lifecycle { precondition }` в модуле VM — запрет размеров не серии B;
- `local.groups` — выражение `for` строит группы Ansible из карты серверов;
- `local_file.inventory` — Terraform пишет инвентарь Ansible по шаблону `templates/inventory.ini.tftpl`;
- `check "lb_responds"` — проверка после apply, которая не блокирует развёртывание.

### 1.2. Переменные и план

```bash
export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP
cp terraform.tfvars.example terraform.tfvars
sed -i "s|203.0.113.10/32|$(curl -s ifconfig.me)/32|" terraform.tfvars
cat terraform.tfvars
terraform init
terraform validate
terraform plan -out=tfplan
```

Найдите в плане адреса `module.vm["web1"].azurerm_linux_virtual_machine.this` и сосчитайте ресурсы: `Plan: 15 to add`.

Проверьте работу `validation` и `precondition`:

```bash
terraform plan -var 'servers={x={role="cache"}}'                       # Invalid value for variable
terraform plan -var 'servers={lb={role="lb", size="Standard_D2s_v5"}}'  # Resource precondition failed
```

### 1.3. Создание

```bash
terraform apply tfplan           # 3-5 минут
terraform output
terraform output -json servers | jq
cat ../ansible/inventory.ini
```

В конце `apply` появится предупреждение `Check block assertion failed`: балансировщик ещё не отвечает — его настроит Ansible. Это и есть назначение блока `check`: сообщить о проблеме, не ломая развёртывание.

!!! success "Проверка задания 1"
    `terraform state list | grep -c azurerm_linux_virtual_machine` выводит `3`; `inventory.ini` содержит группы `[lb]` и `[web]` с публичными IP.

---

## Задание 2. Ansible: роли common, web, lb

```bash
cd ~/advanced/lab2/ansible
cat ansible.cfg site.yml
tree roles
cat roles/lb/templates/lb.conf.j2
ansible all -m wait_for_connection -a timeout=300
ansible all -m ping
ansible-inventory --graph
ansible web -m setup -a "filter=ansible_distribution*"
```

Шаблон балансировщика перебирает `groups['web']` и берёт `private_ip` каждого сервера из инвентаря — список серверов всегда совпадает с тем, что создал Terraform.

```bash
ansible-playbook site.yml --syntax-check
ansible-playbook site.yml --check          # режим проверки: что изменилось бы
ansible-playbook site.yml                  # 2-4 минуты, время задач — от callback profile_tasks
LB=$(cd ../terraform && terraform output -raw lb_url)
for i in 1 2 3 4; do curl -s -D - $LB | grep -E "X-Upstream|<h1>"; done
```

Ответы приходят поочерёдно от `web1` и `web2` (заголовок `X-Upstream`). Откройте `$LB` в браузере на своём ПК — порт 80 NSG открыт только для адреса рабочей VM, поэтому в браузере страница **не откроется**: проверьте это и объясните почему.

Повторный запуск ничего не меняет — плейбук идемпотентен:

```bash
ansible-playbook site.yml | tail -5         # changed=0
ansible-playbook site.yml --tags lb         # только роль lb
ansible-playbook site.yml --list-tasks
```

!!! success "Проверка задания 2"
    `curl` по адресу балансировщика возвращает страницы обоих серверов; повторный `site.yml` — `changed=0` на всех узлах.

---

## Задание 3. Масштабирование и rolling update

### 3.1. Третий веб-сервер

Добавьте сервер в `terraform.tfvars`:

```hcl title="~/advanced/lab2/terraform/terraform.tfvars"
servers = {
  web1 = { role = "web" }
  web2 = { role = "web" }
  web3 = { role = "web" }
  lb   = { role = "lb" }
}
```

```bash
cd ~/advanced/lab2/terraform
terraform plan          # добавляются только ресурсы module.vm["web3"] и меняется inventory
terraform apply -auto-approve
cd ../ansible && ansible-playbook site.yml
for i in $(seq 6); do curl -s -D - $LB -o /dev/null | grep X-Upstream; done
```

С `count` удаление сервера из середины списка сдвинуло бы индексы и пересоздало соседние VM. С `for_each` ключ — имя сервера, поэтому изменения точечные.

### 3.2. Последовательное обновление

Play «Веб-серверы» выполняется с `serial: 1`: серверы обновляются по одному, задача `uri` проверяет новую версию, при ошибке выполнение останавливается (`max_fail_percentage: 0`) и балансировщик продолжает обслуживать остальные.

В соседнем терминале запустите наблюдение:

```bash
while true; do curl -s $LB | grep -oE "Сервер web[0-9]|Версия: <b>[0-9.]+" | paste -sd' '; sleep 0.5; done
```

И обновите версию:

```bash
ansible-playbook site.yml -e app_version=2.0 -e app_color=#2e7d32 --tags web
```

!!! success "Проверка задания 3"
    Во время обновления ответы не прерываются; к концу все три сервера отдают «Версия: 2.0».

---

## Задание 4. Состояние: удалённый backend, блокировка, state, import, moved, дрейф

### 4.1. Удалённое состояние

Локальный `terraform.tfstate` нельзя разделить с коллегами и CI. Создайте учётную запись хранения отдельной конфигурацией и перенесите в неё состояние:

```bash
cd ~/advanced/lab2/terraform/state
terraform init && terraform apply -var resource_group_name=$LAB_RESOURCE_GROUP
cat ../state.hcl
cd ..
cp backend.tf.example backend.tf
terraform init -migrate-state -backend-config=state.hcl      # ответьте yes
ls terraform.tfstate*        # локальное состояние больше не используется
az storage blob list --account-name $(grep storage_account_name state.hcl | cut -d'"' -f2) \
  -c tfstate --auth-mode key -o table
```

### 4.2. Блокировка

Во время `apply` Terraform берёт аренду (lease) на blob состояния. Проверьте: запустите в первом терминале

```bash
terraform apply -var 'tags={course="devops-advanced",lab="lab2",owner="я"}'    # не отвечайте yes
```

и во втором — `terraform plan`. Второй запуск завершится `Error acquiring the state lock` с информацией, кто держит блокировку. Ответьте `no` в первом терминале. Снять «зависшую» блокировку можно командой `terraform force-unlock <ID>` — только если вы уверены, что никто не работает.

### 4.3. Команды state

```bash
terraform state list
terraform state show 'module.vm["lb"].azurerm_public_ip.this'
terraform state list | grep network
```

### 4.4. Рефакторинг без пересоздания: moved

Переименуйте модуль `network` в `net` в `main.tf` (блок `module "net"` и ссылки `module.net.subnet_id`). План предлагает удалить и создать сеть заново — это разрушило бы VM. Добавьте в `main.tf`:

```hcl
moved {
  from = module.network
  to   = module.net
}
```

```bash
terraform plan          # has moved to module.net ... 0 to add, 0 to change, 0 to destroy
terraform apply -auto-approve
```

### 4.5. Импорт существующего ресурса

Создайте ресурс «руками» — группу безопасности приложений:

```bash
az network asg create -g $LAB_RESOURCE_GROUP -n lab2-manual-asg -l germanywestcentral -o table
```

Опишите его в коде и импортируйте блоком `import`:

```hcl title="main.tf"
import {
  to = azurerm_application_security_group.manual
  id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${var.resource_group_name}/providers/Microsoft.Network/applicationSecurityGroups/lab2-manual-asg"
}

data "azurerm_client_config" "current" {}

resource "azurerm_application_security_group" "manual" {
  name                = "lab2-manual-asg"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = var.location
}
```

```bash
terraform plan          # 1 to import, 0 to add
terraform apply -auto-approve
```

!!! tip "Генерация кода"
    `terraform plan -generate-config-out=generated.tf` сам напишет блок `resource` для импортируемого объекта — удобно для сложных ресурсов.

### 4.6. Дрейф

Измените ресурс в обход Terraform:

```bash
NSG=$(az network nsg list -g $LAB_RESOURCE_GROUP --query "[?starts_with(name,'lab2-')].name" -o tsv)
VM1=$(az vm list -g $LAB_RESOURCE_GROUP --query "[?ends_with(name,'-web1')].name" -o tsv)
az network nsg rule update -g $LAB_RESOURCE_GROUP --nsg-name $NSG -n http --destination-port-ranges 80 8080 -o none
az vm update -g $LAB_RESOURCE_GROUP -n $VM1 --set tags.created=manual -o none
terraform plan -refresh-only     # что изменилось в Azure
terraform plan                   # Terraform вернёт правило NSG к коду; метку created игнорирует (ignore_changes)
terraform apply -auto-approve
```

!!! success "Проверка задания 4"
    `terraform state list` работает с backend `azurerm` (`terraform init` показывает `Successfully configured the backend "azurerm"`); после `moved` и `import` план — `No changes`; дрейф правила NSG устранён.

---

## Задание 5. Интеграция: Terraform запускает Ansible

Ресурс `terraform_data.ansible` с провижинером `local-exec` запускает плейбук после создания или замены любой VM (`triggers_replace` — идентификаторы VM).

```bash
cd ~/advanced/lab2/terraform
terraform apply -var run_ansible=true -auto-approve       # сразу после apply выполняется site.yml
terraform apply -replace='module.vm["web2"].azurerm_linux_virtual_machine.this' -var run_ansible=true -auto-approve
curl -s $LB | grep "<h1>"
```

После пересоздания `web2` Ansible настроил новый сервер автоматически, а `check` перестал выдавать предупреждение.

!!! note "Когда так делать"
    Провижинеры — «последнее средство»: Terraform не знает, что сделал скрипт. В промышленной практике чаще разделяют шаги в конвейере CI (`terraform apply` → `ansible-playbook`) или используют готовые образы (Packer) и cloud-init. Конвейер вы построите в ЛР 3.

---

## Задание 6. Тесты конфигурации: terraform test

```bash
cd ~/advanced/lab2/terraform
cat tests/servers.tftest.hcl
terraform test
```

Тесты запускаются с **поддельными провайдерами** (`mock_provider`) и подменёнными модулями (`override_module`): в Azure ничего не создаётся, проверяется логика — группы Ansible, содержимое инвентаря, отказ при неверной роли (`expect_failures`).

Добавьте свой тест: сервер с ролью `db` попадает в группу `db` инвентаря.

!!! success "Проверка задания 6"
    `terraform test` — `Success! 4 passed, 0 failed.`

---

## Задание 7. Удаление ресурсов

```bash
cd ~/advanced/lab2/terraform
terraform destroy -auto-approve                 # VM, сеть, ASG
cd state && terraform destroy -var resource_group_name=$LAB_RESOURCE_GROUP -auto-approve
az resource list -g $LAB_RESOURCE_GROUP -o table
```

!!! warning "Не забудьте"
    Три VM работают ≈ 0,12 USD/ч. Если работа не закончена, оставьте ресурсы до следующего занятия, но выключите VM: `az vm deallocate --ids $(az vm list -g $LAB_RESOURCE_GROUP --query [].id -o tsv)`.

## Дополнительные задания

1. Рабочие пространства: `terraform workspace new stage`, `terraform apply -var prefix=stage` — вторая копия среды с отдельным состоянием. Как `terraform.workspace` использовать в именах ресурсов?
2. Динамический инвентарь: установите `azure.azcollection` (`ansible-galaxy collection install azure.azcollection` и её зависимости) и опишите `azure_rm.yml` с группировкой по метке `role` вместо файла от Terraform.
3. Вынесите модуль `linux-vm` в отдельный Git-репозиторий и подключите его `source = "git::ssh://node1/~/repos/tf-linux-vm.git?ref=v1.0"`.
4. Секреты: зашифруйте `app_color` командой `ansible-vault encrypt_string` и запустите плейбук с `--ask-vault-pass`.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `"name" cannot be blank` в `data.azurerm_resource_group` | Не задана `TF_VAR_resource_group_name` (новый терминал): `export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP` |
| `AllocationFailed ... sufficient capacity` | В регионе закончились VM нужного размера. Укажите другой регион: `-var location=francecentral` |
| `a resource with the ID ... already exists` после сбоя apply | Недосозданная VM осталась в Azure. Удалите её (`az vm delete`) или импортируйте (`terraform import`) |
| Ansible: `UNREACHABLE` / `Connection timed out` | В `allowed_cidr` не тот адрес: нужен `curl ifconfig.me` с рабочей VM, а не адрес вашего ПК |
| Ansible: `Could not get lock /var/lib/dpkg/lock` | На новой VM ещё работает cloud-init; роль common ждёт его (`cloud-init status --wait`) — запустите плейбук повторно |
| `Error acquiring the state lock` | Другой процесс держит блокировку; дождитесь его или `terraform force-unlock <ID>` |
| `AuthorizationFailed` при создании группы ресурсов | Удостоверению разрешено работать только внутри `$LAB_RESOURCE_GROUP` |
