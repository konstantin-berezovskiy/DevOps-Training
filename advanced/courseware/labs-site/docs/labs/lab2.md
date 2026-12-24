# ЛР 2. Инфраструктура как код: Terraform описывает, Ansible настраивает

**Время:** 5 академических часов · **Стенд:** `workstation`, `node1`, `node2`, песочница Azure (`$LAB_RESOURCE_GROUP`) · **Модуль:** 2. Инфраструктура как код

!!! tip "Без Azure"
    Вариант работы для локальных VM Hyper-V (серверы 214 и 223): [ЛР 2 (Hyper-V)](lab2-hyperv.md).

## Цели

После выполнения работы вы сможете:

- описывать инфраструктуру модулями Terraform с `for_each`, динамическими блоками и проверками (`validation`, `check`);
- хранить состояние удалённо с блокировкой и работать с ним командами `terraform state`, `import`, `moved`;
- обнаруживать дрейф конфигурации и тестировать конфигурацию командой `terraform test`;
- генерировать инвентарь Ansible из Terraform и настраивать серверы ролями;
- выполнять последовательное обновление (rolling update) серверов за балансировщиком;
- связать Terraform и Ansible в один процесс развёртывания.

## Схема работы

```text
 workstation                          Azure: группа $LAB_RESOURCE_GROUP
 ┌──────────────────────────┐  API   ┌───────────────────────────────────────────┐
 │ terraform/ ──────────────┼──────► │ VNet 10.50.0.0/16, NSG (правила ЛР 2)      │
 │   └ inventory.ini ─┐     │        │ Storage: tfstate (состояние Terraform)     │
 │ ansible/ ◄─────────┘     │        └───────────────────────────────────────────┘
 │   site.yml ──── SSH ─────┼──► node1: nginx :8081 (web) + :8082 (lb) ──► node1:8081, node2:8081
 └──────────────────────────┘    node2: nginx :8081 (web)
```

Новые VM в этой работе не создаются: веб-серверы — существующие узлы стенда `node1` и `node2`. Terraform создаёт облачную часть (сеть, группу безопасности, хранилище состояния) и **описывает** серверы: из переменной `servers` он строит инвентарь Ansible. Ansible настраивает на узлах веб-сайт и балансировщик.

Рабочая VM входит в Azure через **управляемое удостоверение** (`ARM_USE_MSI=true`): у него роль Contributor только на вашу группу-песочницу.

!!! info "Порты ЛР 2"
    Сайты ЛР 2 — отдельные файлы nginx на портах **8081** (веб) и **8082** (балансировщик). Порты 80 и 8080 на `node1` заняты сайтами базового курса, их настройки работа не меняет.

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка | 10 мин |
| 1 | Модули и for_each: сеть и описание серверов | 40 мин |
| 2 | Ansible: роли common, web, lb | 45 мин |
| 3 | Масштабирование и rolling update | 30 мин |
| 4 | Состояние: удалённый backend, блокировка, state, import, moved, дрейф | 55 мин |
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
ssh node1 hostname; ssh node2 hostname
```

Внешний адрес, с которого рабочая VM выходит в интернет (через NAT Gateway стенда), понадобится для правил NSG:

```bash
curl -s ifconfig.me; echo
```

!!! success "Проверка задания 0"
    `az group show` выводит вашу группу, `terraform version` — версию 1.10 или новее, оба узла отвечают на `ssh`.

---

## Задание 1. Модули и for_each: сеть и описание серверов

### 1.1. Структура конфигурации

```bash
cd ~/advanced/lab2/terraform
cat versions.tf variables.tf
cat main.tf
cat modules/network/main.tf
cat templates/inventory.ini.tftpl
```

Обратите внимание:

- `variable "servers"` — карта объектов «имя → адрес и роли» с тремя проверками `validation`: допустимые роли, ровно один балансировщик, корректный адрес;
- `module "network"` — сеть и NSG; `dynamic "security_rule"` создаёт правило на каждый элемент `rules`;
- `local.groups` — выражения `for` и `flatten` строят группы Ansible из карты серверов (`{ web = ["node1", "node2"], lb = ["node1"] }`);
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

В плане — случайный суффикс имён, сеть, подсеть, NSG, привязка NSG к подсети и файл инвентаря: `Plan: 6 to add`.

Проверьте работу `validation`:

```bash
terraform plan -var 'servers={node1={address="10.10.1.11", roles=["cache","lb"]}}'     # Роли сервера: web, lb или db
terraform plan -var 'servers={node1={address="10.10.1.11", roles=["web"]}}'            # Роль lb должна быть ровно у одного сервера
terraform console                       # попробуйте: local.groups, local.lb_url, var.servers["node2"].roles  (exit — выход)
```

### 1.3. Создание

```bash
terraform apply tfplan
terraform output
cat ../ansible/inventory.ini
az resource list -g $LAB_RESOURCE_GROUP -o table
```

В конце `apply` появится предупреждение `Check block assertion failed`: балансировщик ещё не отвечает — его настроит Ansible. Это и есть назначение блока `check`: сообщить о проблеме, не ломая развёртывание.

!!! success "Проверка задания 1"
    В Azure есть VNet и NSG с префиксом `lab2-`; `inventory.ini` содержит группы `[lb]` (node1) и `[web]` (node1, node2) и переменные `web_port=8081`, `lb_port=8082`.

---

## Задание 2. Ansible: роли common, web, lb

```bash
cd ~/advanced/lab2/ansible
cat ansible.cfg site.yml
tree roles
cat roles/web/templates/lab2-web.conf.j2 roles/lb/templates/lb.conf.j2
ansible all -m ping
ansible-inventory --graph
ansible web -m setup -a "filter=ansible_distribution*"
```

Шаблон балансировщика перебирает `groups['web']` и берёт `private_ip` каждого сервера из инвентаря — список серверов всегда совпадает с описанием в Terraform.

```bash
ansible-playbook site.yml --syntax-check
ansible-playbook site.yml --check          # режим проверки: что изменилось бы
ansible-playbook site.yml                  # 1-2 минуты, время задач — от callback profile_tasks
LB=$(cd ../terraform && terraform output -raw lb_url)
for i in 1 2 3 4; do curl -s -D - $LB | grep -E "X-Upstream|<h1>"; done
curl -s $LB/health; echo
curl -s -o /dev/null -w "%{http_code}\n" http://node1/     # сайт базового курса на порту 80 работает как прежде
```

Ответы приходят поочерёдно от `node1` и `node2` (заголовок `X-Upstream`).

Повторный запуск ничего не меняет — плейбук идемпотентен:

```bash
ansible-playbook site.yml | tail -5         # changed=0
ansible-playbook site.yml --tags lb         # только роль lb
ansible-playbook site.yml --list-tasks
```

!!! success "Проверка задания 2"
    `curl $LB` возвращает страницы обоих узлов; повторный `site.yml` — `changed=0` на всех узлах.

---

## Задание 3. Масштабирование и rolling update

### 3.1. Третий веб-сервер

Сделайте веб-сервером и саму рабочую VM: добавьте её в `terraform.tfvars`.

```hcl title="~/advanced/lab2/terraform/terraform.tfvars"
servers = {
  node1       = { address = "10.10.1.11", roles = ["web", "lb"] }
  node2       = { address = "10.10.1.12", roles = ["web"] }
  workstation = { address = "10.10.1.10", roles = ["web"] }
}
```

```bash
cd ~/advanced/lab2/terraform
terraform plan          # меняется только inventory.ini
terraform apply -auto-approve
cd ../ansible && ansible-playbook site.yml
for i in $(seq 6); do curl -s -D - $LB -o /dev/null | grep X-Upstream; done
```

Ключ `for_each` и групп — имя сервера, поэтому добавление или удаление сервера меняет только его записи. С `count` и списком удаление элемента из середины сдвинуло бы индексы всех следующих.

### 3.2. Последовательное обновление

Play «Веб-серверы» выполняется с `serial: 1`: серверы обновляются по одному, задача `uri` проверяет новую версию, при ошибке выполнение останавливается (`max_fail_percentage: 0`) и балансировщик продолжает обслуживать остальные.

В соседнем терминале запустите наблюдение:

```bash
LB=http://10.10.1.11:8082
while true; do curl -s $LB | grep -oE "Сервер [a-z0-9]+|Версия: <b>[0-9.]+" | paste -sd' '; sleep 0.5; done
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
terraform state show 'module.network.azurerm_network_security_group.this'
terraform state list | grep network
```

### 4.4. Рефакторинг без пересоздания: moved

Переименуйте модуль `network` в `net` (блок `module "net"` в `main.tf` и ссылку `module.net.nsg_name` в `outputs.tf`). План предлагает удалить и создать сеть заново — в реальной инфраструктуре это отключило бы все серверы сети. Добавьте в `main.tf`:

```hcl
moved {
  from = module.network
  to   = module.net
}
```

```bash
terraform init          # модуль с новым именем нужно «установить» заново (Module not installed)
terraform plan          # has moved to module.net ... 0 to add, 0 to change, 0 to destroy
terraform apply -auto-approve
```

### 4.5. Импорт существующего ресурса

Создайте ресурс «руками» — группу безопасности приложений:

```bash
az network asg create -g $LAB_RESOURCE_GROUP -n lab2-manual-asg -l $(az group show -n $LAB_RESOURCE_GROUP --query location -o tsv) -o table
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
  location            = local.location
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
NSG=$(terraform output -raw nsg_name)
az network nsg rule update -g $LAB_RESOURCE_GROUP --nsg-name $NSG -n lb --destination-port-ranges 8082 9999 -o none
terraform plan -refresh-only     # что изменилось в Azure
terraform plan                   # Terraform вернёт правило NSG к коду
terraform apply -auto-approve
```

!!! success "Проверка задания 4"
    `terraform state list` работает с backend `azurerm` (`terraform init` показывает `Successfully configured the backend "azurerm"`); после `moved` и `import` план — `No changes`; дрейф правила NSG устранён.

---

## Задание 5. Интеграция: Terraform запускает Ansible

Ресурс `terraform_data.ansible` с провижинером `local-exec` запускает плейбук, когда меняется инвентарь (`triggers_replace` — хеш содержимого `inventory.ini`): сменился состав серверов, роли или порты.

```bash
cd ~/advanced/lab2/terraform
terraform apply -var run_ansible=true -auto-approve       # сразу после apply выполняется site.yml
```

Уберите `workstation` из `servers` в `terraform.tfvars` и примените снова:

```bash
terraform apply -var run_ansible=true -auto-approve       # инвентарь изменился -> плейбук перезапущен
for i in $(seq 4); do curl -s -D - $LB -o /dev/null | grep X-Upstream; done   # только node1 и node2
```

Ansible сам переписал upstream балансировщика, а `check` не выдаёт предупреждения: балансировщик отвечает.

!!! note "Когда так делать"
    Провижинеры — «последнее средство»: Terraform не знает, что сделал скрипт. В промышленной практике чаще разделяют шаги в конвейере CI (`terraform apply` → `ansible-playbook`) или используют готовые образы (Packer) и cloud-init. Конвейер вы построите в ЛР 3.

---

## Задание 6. Тесты конфигурации: terraform test

```bash
cd ~/advanced/lab2/terraform
cat tests/servers.tftest.hcl
terraform test
```

Тесты запускаются с **поддельными провайдерами** (`mock_provider`) и подменённым модулем сети (`override_module`): в Azure ничего не создаётся, проверяется логика — группы Ansible, содержимое инвентаря, адрес балансировщика, отказ при неверной роли и при двух балансировщиках (`expect_failures`).

Добавьте свой тест: сервер с ролью `db` попадает в группу `db` инвентаря.

!!! success "Проверка задания 6"
    `terraform test` — `Success! 5 passed, 0 failed.` (четыре теста решения и ваш)

---

## Задание 7. Удаление ресурсов

```bash
cd ~/advanced/lab2/ansible
ansible-playbook cleanup.yml                    # убрать сайты ЛР 2 с серверов (nginx базового курса остаётся)
cd ../terraform
terraform destroy -auto-approve                 # сеть, NSG, ASG, инвентарь
rm backend.tf && terraform init -migrate-state -force-copy   # вернуть состояние в локальный файл
cd state && terraform destroy -var resource_group_name=$LAB_RESOURCE_GROUP -auto-approve
az resource list -g $LAB_RESOURCE_GROUP -o table               # пусто
```

!!! warning "Порядок важен"
    Сначала `destroy` основной конфигурации, потом учётной записи хранения: в ней лежит состояние основной конфигурации.

## Дополнительные задания

1. Рабочие пространства: `terraform workspace new stage`, `terraform apply -var prefix=stage` — вторая копия среды с отдельным состоянием. Как `terraform.workspace` использовать в именах ресурсов?
2. Роль `db`: добавьте роль с PostgreSQL на `node2` (`roles = ["web", "db"]`) и проверьте, что Terraform и тесты принимают новую группу.
3. Вынесите модуль `network` в отдельный Git-репозиторий и подключите его `source = "git::ssh://node1/~/repos/tf-network.git?ref=v1.0"`.
4. Секреты: зашифруйте `app_color` командой `ansible-vault encrypt_string` и запустите плейбук с `--ask-vault-pass`.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `"name" cannot be blank` в `data.azurerm_resource_group` | Не задана `TF_VAR_resource_group_name` (новый терминал): `export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP` |
| Ansible: `UNREACHABLE` для `workstation` | Ключ `~/.ssh/id_ed25519.pub` не разрешён для входа на саму рабочую VM: `cat ~/.ssh/id_ed25519.pub >> ~/.ssh/authorized_keys` |
| nginx: `bind() to 0.0.0.0:8081 failed (Address already in use)` | Порт занят другой программой: `sudo ss -ltnp | grep 8081`; задайте другой порт `-var web_port=8091` |
| `curl $LB` — `Connection refused` | Плейбук ещё не выполнен или `LB` пустая (новый терминал): `LB=$(cd ~/advanced/lab2/terraform && terraform output -raw lb_url)` |
| `Error acquiring the state lock` | Другой процесс держит блокировку; дождитесь его или `terraform force-unlock <ID>` |
| `AuthorizationFailed` при создании группы ресурсов | Удостоверению разрешено работать только внутри `$LAB_RESOURCE_GROUP` |
