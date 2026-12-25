# ЛР 2 (Hyper-V). Инфраструктура как код: Terraform описывает, Ansible настраивает

**Время:** 5 академических часов · **Стенд:** локальные VM Hyper-V на серверах 214 и 223: `workstation` (192.168.56.10), `node1` (.11), `node2` (.12) · **Модуль:** 2. Инфраструктура как код

Это вариант [ЛР 2](lab2.md) без Azure: все задания выполняются на VM вашего сервера. Цели, роли Ansible и порядок заданий те же.

## Цели

После выполнения работы вы сможете:

- описывать инфраструктуру модулями Terraform с `for_each`, динамическими блоками и проверками (`validation`, `check`);
- хранить состояние удалённо с блокировкой и работать с ним командами `state`, `import`, `moved`;
- обнаруживать дрейф конфигурации и тестировать конфигурацию командой `test`;
- генерировать инвентарь Ansible из Terraform и настраивать серверы ролями;
- выполнять последовательное обновление (rolling update) серверов за балансировщиком;
- связать Terraform и Ansible в один процесс развёртывания.

## Схема работы

```text
 Сервер 214 / 223 (Windows Server, Hyper-V), сеть LabNAT 192.168.56.0/24
 ┌ workstation .10 ─────────────────────────┐
 │ terraform/ ── Docker API ─► сеть lab2-*  │
 │   │                         шлюз :8090 ──┼──► node1 .11: nginx :8082 (lb) ──► :8081 на node1 и node2
 │   │                         PostgreSQL (состояние)         и nginx :8081 (web)
 │   └► inventory.ini ─► ansible/ ── SSH ───┼──► node1, node2
 └──────────────────────────────────────────┘    node2 .12: nginx :8081 (web)
```

Новые VM не создаются: веб-серверы — существующие `node1` и `node2`. Terraform **описывает** их и строит инвентарь Ansible. Роль облака играет Docker на рабочей VM: через его API Terraform создаёт сеть, входной шлюз и хранилище состояния.

| В варианте Azure | В этом варианте |
|---|---|
| Провайдер `azurerm`, управляемое удостоверение | Провайдер `docker`, локальный Docker |
| VNet и подсеть | Сеть Docker 10.50.1.0/24 |
| NSG: правила «порт и источник» | Шлюз nginx: на каждое правило порт и список `allow` / `deny` |
| Состояние в Storage, блокировка через аренду blob | Состояние в PostgreSQL, блокировка средствами базы |
| Импорт группы ASG | Импорт сети Docker |

!!! info "Terraform и OpenTofu"
    Из сети учебного центра реестры Terraform и OpenTofu недоступны, поэтому используется **OpenTofu** — открытая ветка Terraform с тем же языком и командами. Программа и провайдеры взяты из выпусков на GitHub и лежат в локальном каталоге. Вместо `terraform plan` пишите `tofu plan`. Файлы работы написаны на обычном HCL.

!!! info "Порты"
    8081 — веб-серверы, 8082 — балансировщик, 8090 — шлюз для пользователей, 8091 — диагностика (только с рабочей VM), 5433 — PostgreSQL (только `127.0.0.1`).

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка | 10 мин |
| 1 | Модули и for_each: сеть, шлюз и описание серверов | 40 мин |
| 2 | Ansible: роли common, web, lb | 45 мин |
| 3 | Масштабирование и rolling update | 30 мин |
| 4 | Состояние: удалённый backend, блокировка, state, moved, import, дрейф | 55 мин |
| 5 | Интеграция: Terraform запускает Ansible | 20 мин |
| 6 | Тесты конфигурации: tofu test | 15 мин |
| 7 | Удаление ресурсов | 10 мин |

Эталонное решение — `~/course/advanced/labs/lab2-hyperv` (Terraform) и `~/course/advanced/labs/lab2/ansible` (Ansible).

---

## Задание 0. Подготовка

На сервере 214 или 223 откройте ярлык **«DevOps углублённый — локальный стенд (Hyper-V)»** на рабочем столе: VS Code подключится к рабочей VM и покажет папку `~/advanced`, описания и файлы работ. Терминал — меню «Терминал» → «Новый терминал». Без VS Code подключитесь из PowerShell:

```powershell
ssh local-ws
```

Дальше все команды выполняются на рабочей VM:

```bash
bash ~/course/advanced/labs/lab2-hyperv/setup-local.sh      # OpenTofu и провайдеры; если уже установлены, займёт секунды
mkdir -p ~/advanced/lab2-hyperv && cd ~/advanced/lab2-hyperv
cp -r ~/course/advanced/labs/lab2-hyperv/terraform .
cp -r ~/course/advanced/labs/lab2/ansible .
tree -a -I .terraform
cat ~/.tofurc                      # откуда берутся провайдеры
ssh node1 hostname; ssh node2 hostname
```

!!! success "Проверка задания 0"
    `tofu version` выводит версию 1.10 или новее, оба узла отвечают на `ssh`, `docker ps` работает без `sudo`.

---

## Задание 1. Модули и for_each: сеть, шлюз и описание серверов

### 1.1. Структура конфигурации

```bash
cd ~/advanced/lab2-hyperv/terraform
cat versions.tf variables.tf
cat main.tf
cat modules/network/main.tf modules/network/gateway.conf.tftpl
cat templates/inventory.ini.tftpl
```

Обратите внимание:

- `variable "servers"` — карта «имя → адрес и роли» с тремя проверками `validation`: допустимые роли, ровно один балансировщик, корректный адрес;
- `module "network"` — сеть и шлюз; `dynamic "ports"` публикует порт на каждый элемент `rules`, а шаблон `gateway.conf.tftpl` создаёт для него правила `allow` и `deny`;
- `local.groups` — выражения `for` и `flatten` строят группы Ansible из карты серверов;
- `local_file.inventory` — Terraform пишет инвентарь Ansible по шаблону;
- `check "lb_responds"` — проверка после apply, которая не блокирует развёртывание.

### 1.2. Переменные и план

```bash
cp terraform.tfvars.example terraform.tfvars
cat terraform.tfvars
tofu init
tofu validate
tofu plan -out=tfplan
```

В плане — случайный суффикс имён, сеть, образ и контейнер шлюза, файл инвентаря: `Plan: 5 to add`.

Проверьте работу `validation`:

```bash
tofu plan -var 'servers={node1={address="192.168.56.11", roles=["cache","lb"]}}'     # Роли сервера: web, lb или db
tofu plan -var 'servers={node1={address="192.168.56.11", roles=["web"]}}'            # Роль lb должна быть ровно у одного сервера
tofu console                       # попробуйте: local.groups, local.gateway_url, var.servers["node2"].roles  (exit — выход)
```

### 1.3. Создание

```bash
tofu apply tfplan
tofu output
cat ../ansible/inventory.ini
docker ps; docker network ls
docker exec $(tofu output -raw gateway_name) cat /etc/nginx/conf.d/default.conf
```

В конце `apply` появится предупреждение проверки `lb_responds`: приложение ещё не отвечает, его настроит Ansible. Для этого и нужен блок `check`: сообщить о проблеме, не ломая развёртывание.

!!! success "Проверка задания 1"
    `docker ps` показывает контейнер `lab2-…-gateway` с портами 8090 и 8091; `inventory.ini` содержит группы `[lb]` (node1) и `[web]` (node1, node2) и переменные `web_port=8081`, `lb_port=8082`.

---

## Задание 2. Ansible: роли common, web, lb

```bash
cd ~/advanced/lab2-hyperv/ansible
cat ansible.cfg site.yml
tree roles
cat roles/web/templates/lab2-web.conf.j2 roles/lb/templates/lb.conf.j2
ansible all -m ping
ansible-inventory --graph
ansible web -m setup -a "filter=ansible_distribution*"
```

Шаблон балансировщика перебирает `groups['web']` и берёт `private_ip` каждого сервера из инвентаря, поэтому список серверов всегда совпадает с описанием в Terraform.

```bash
ansible-playbook site.yml --syntax-check
ansible-playbook site.yml                  # 1-2 минуты, время задач — от callback profile_tasks
LB=http://192.168.56.10:8090               # вход через шлюз
for i in 1 2 3 4; do curl -s -D - $LB | grep -E "X-Upstream|<h1>"; done
curl -s $LB/health; echo
```

Ответы приходят поочерёдно от `node1` и `node2` (заголовок `X-Upstream`). Запрос проходит путь: шлюз → балансировщик на `node1` → один из веб-серверов.

Проверьте правила шлюза. Порт 8091 разрешён только для рабочей VM:

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://192.168.56.10:8091/health              # 200
ssh node2 'curl -s -o /dev/null -w "%{http_code}\n" http://192.168.56.10:8091/health'  # 403
ssh node2 'curl -s -o /dev/null -w "%{http_code}\n" http://192.168.56.10:8090/health'  # 200
```

Повторный запуск ничего не меняет — плейбук идемпотентен. Режим проверки показывает будущие изменения:

```bash
ansible-playbook site.yml | grep changed=                             # changed=0
ansible-playbook site.yml --check --diff -e app_color=#6a1b9a --tags web   # что изменилось бы
ansible-playbook site.yml --tags lb                                   # только роль lb
ansible-playbook site.yml --list-tasks
```

!!! note "Почему `--check` не в начале"
    На чистом узле режим проверки остановится с ошибкой: nginx ещё не установлен, и следующим задачам нечего проверять. `--check` полезен для изменений уже настроенных серверов.

!!! success "Проверка задания 2"
    `curl $LB` возвращает страницы обоих узлов; повторный `site.yml` — `changed=0` на всех узлах; с `node2` порт 8091 отвечает 403.

---

## Задание 3. Масштабирование и rolling update

### 3.1. Третий веб-сервер

Сделайте веб-сервером и саму рабочую VM: добавьте её в `terraform.tfvars`.

```hcl title="~/advanced/lab2-hyperv/terraform/terraform.tfvars"
servers = {
  node1       = { address = "192.168.56.11", roles = ["web", "lb"] }
  node2       = { address = "192.168.56.12", roles = ["web"] }
  workstation = { address = "192.168.56.10", roles = ["web"] }
}
```

```bash
cd ~/advanced/lab2-hyperv/terraform
tofu plan               # заменяется только inventory.ini
tofu apply -auto-approve
cd ../ansible && ansible-playbook site.yml
for i in $(seq 6); do curl -s -D - $LB -o /dev/null | grep X-Upstream; done
```

Ключ карты — имя сервера, поэтому добавление или удаление сервера меняет только его записи. Со списком и `count` удаление элемента из середины сдвинуло бы индексы всех следующих.

### 3.2. Последовательное обновление

Play «Веб-серверы» выполняется с `serial: 1`: серверы обновляются по одному, задача `uri` проверяет новую версию, при ошибке выполнение останавливается, а балансировщик продолжает обслуживать остальные.

В соседнем терминале запустите наблюдение:

```bash
LB=http://192.168.56.10:8090
while true; do curl -s $LB | grep -oE "Сервер [a-z0-9]+|Версия: <b>[0-9.]+" | paste -sd' '; sleep 0.5; done
```

И обновите версию:

```bash
ansible-playbook site.yml -e app_version=2.0 -e app_color=#2e7d32 --tags web
```

!!! success "Проверка задания 3"
    Во время обновления ответы не прерываются; к концу все три сервера отдают «Версия: 2.0».

---

## Задание 4. Состояние: удалённый backend, блокировка, state, moved, import, дрейф

### 4.1. Удалённое состояние

Локальный `terraform.tfstate` нельзя разделить с коллегами и CI. Создайте базу PostgreSQL отдельной конфигурацией и перенесите в неё состояние:

```bash
cd ~/advanced/lab2-hyperv/terraform/state
cat main.tf
tofu init && tofu apply
ls -l ../state.hcl                 # права 0600: внутри строка подключения с паролем
cd ..
cp backend.tf.example backend.tf
tofu init -migrate-state -backend-config=state.hcl      # ответьте yes
ls -l terraform.tfstate*           # локальный файл теперь пустой, рядом резервная копия
docker exec lab2-tfstate psql -U tfstate -c 'select id, name, length(data) from terraform_remote_state.states'
```

!!! warning "Состояние содержит секреты"
    В состоянии значения лежат открытым текстом, поэтому доступ к хранилищу ограничивают, а `state.hcl` и `*.tfstate` не попадают в Git (см. `.gitignore`).

### 4.2. Блокировка

Во время операции OpenTofu берёт блокировку в базе. Проверьте: запустите в первом терминале

```bash
tofu apply -var 'tags={course="devops-advanced",lab="lab2",owner="me"}'    # не отвечайте yes
```

и во втором — `tofu plan`. Второй запуск завершится `Error acquiring the state lock` с информацией, кто держит блокировку. Ответьте `no` в первом терминале.

Посмотрите и на сам план: метки сети Docker нельзя изменить на месте, поэтому сеть и шлюз помечены `must be replaced`. Такие строки в плане читают особенно внимательно.

### 4.3. Команды state

```bash
tofu state list
tofu state show module.network.docker_network.this
tofu state list | grep network
```

### 4.4. Рефакторинг без пересоздания: moved

Переименуйте модуль `network` в `net`:

```bash
sed -i 's/module "network"/module "net"/; s/module\.network/module.net/' main.tf
sed -i 's/module\.network/module.net/' outputs.tf tests/servers.tftest.hcl
tofu init          # модуль с новым именем нужно «установить» заново
tofu plan          # 3 to add, 3 to destroy: шлюз был бы удалён и создан заново
```

В реальной инфраструктуре это остановило бы вход для пользователей. Добавьте в конец `main.tf`:

```hcl
moved {
  from = module.network
  to   = module.net
}
```

```bash
tofu plan          # has moved to module.net ... 0 to add, 0 to change, 0 to destroy
tofu apply -auto-approve
```

### 4.5. Импорт существующего ресурса

Создайте ресурс «руками»:

```bash
docker network create lab2-manual
```

Опишите его в `main.tf` и импортируйте блоком `import`. Идентификатор сети находит источник данных:

```hcl title="main.tf"
data "docker_network" "manual" {
  name = "lab2-manual"
}

import {
  to = docker_network.manual
  id = data.docker_network.manual.id
}

resource "docker_network" "manual" {
  name = "lab2-manual"
}
```

```bash
tofu plan          # 1 to import, 0 to add
tofu apply -auto-approve
```

После импорта удалите из `main.tf` блоки `data` и `import`: они выполнили свою работу. Ресурс `docker_network.manual` остаётся.

### 4.6. Дрейф

Измените ресурс в обход Terraform:

```bash
GW=$(tofu output -raw gateway_name)
docker update --memory 64m --memory-swap 64m $GW
tofu plan -refresh-only          # что изменилось: memory 128 -> 64
tofu plan                        # Terraform вернёт значение из кода: 64 -> 128
tofu apply -auto-approve
```

А теперь удалите шлюз совсем:

```bash
docker rm -f $GW
curl -s -m 3 $LB || echo "шлюз не отвечает"
tofu plan                        # has been deleted ... 1 to add
tofu apply -auto-approve
curl -s $LB/health; echo
```

!!! success "Проверка задания 4"
    `tofu init` показывал `Successfully configured the backend "pg"`; после `moved`, `import` и устранения дрейфа план — `0 to add, 0 to change, 0 to destroy`; шлюз снова отвечает.

---

## Задание 5. Интеграция: Terraform запускает Ansible

Ресурс `terraform_data.ansible` с провижинером `local-exec` запускает плейбук, когда меняется инвентарь (`triggers_replace` — хеш содержимого `inventory.ini`).

```bash
cd ~/advanced/lab2-hyperv/terraform
tofu apply -var run_ansible=true -auto-approve       # сразу после apply выполняется site.yml
```

Выведите `workstation` из работы. Сначала уберите с неё сайт, пока она есть в инвентаре: после удаления из `servers` Ansible о ней уже не узнает.

```bash
(cd ../ansible && ansible-playbook cleanup.yml --limit workstation)
```

Уберите `workstation` из `servers` в `terraform.tfvars` и примените снова:

```bash
tofu apply -var run_ansible=true -auto-approve       # инвентарь изменился -> плейбук перезапущен
for i in $(seq 4); do curl -s -D - $LB -o /dev/null | grep X-Upstream; done   # только node1 и node2
```

Версия на серверах снова 1.0: плейбук запускается без `-e app_version=2.0`, а значение по умолчанию задано в `group_vars/all.yml`. Постоянные значения хранят в коде, а не в параметрах запуска.

!!! note "Когда так делать"
    Провижинеры — «последнее средство»: Terraform не знает, что сделал скрипт. В промышленной практике чаще разделяют шаги в конвейере CI или используют готовые образы (Packer) и cloud-init.

---

## Задание 6. Тесты конфигурации: tofu test

```bash
cd ~/advanced/lab2-hyperv/terraform
cat tests/servers.tftest.hcl
tofu test
```

Тесты используют **поддельные провайдеры** (`mock_provider`) и подменённый модуль сети (`override_module`): в Docker ничего не создаётся, проверяется логика — группы Ansible, содержимое инвентаря, адреса, отказ при неверной роли и при двух балансировщиках (`expect_failures`).

Добавьте свой тест: сервер с ролью `db` попадает в группу `db` инвентаря.

??? tip "Решение"
    ```hcl
    run "db_group" {
      command = apply
      variables {
        servers = {
          node1 = { address = "192.168.56.11", roles = ["web", "lb"] }
          node2 = { address = "192.168.56.12", roles = ["web", "db"] }
        }
      }
      assert {
        condition     = strcontains(local_file.inventory.content, "[db]\nnode2 ")
        error_message = "Сервер с ролью db должен попасть в группу db"
      }
    }
    ```

!!! success "Проверка задания 6"
    `tofu test` — `Success! 5 passed, 0 failed.` (четыре готовых теста и ваш)

---

## Задание 7. Удаление ресурсов

```bash
cd ~/advanced/lab2-hyperv/ansible
ansible-playbook cleanup.yml                    # убрать сайты ЛР 2 с серверов
cd ../terraform
tofu destroy -auto-approve                      # шлюз, сети, инвентарь
rm backend.tf && tofu init -migrate-state -force-copy   # вернуть состояние в локальный файл
cd state && tofu destroy -auto-approve          # PostgreSQL и его том
docker ps -a; docker network ls                 # ресурсов lab2 нет
```

!!! warning "Порядок важен"
    Сначала `destroy` основной конфигурации, потом базы: в ней лежит состояние основной конфигурации.

## Дополнительные задания

1. Рабочие пространства: `tofu workspace new stage` — вторая копия с отдельным состоянием. Какие переменные (`prefix`, `gateway_port`) нужно изменить, чтобы копии не мешали друг другу? Учтите, что адресное пространство сети и `inventory.ini` у них тоже общие.
2. Добавьте в `rules` правило `node2`, которое открывает на порту 8092 прямой доступ к веб-серверу `node2`. Сколько строк кода потребовалось?
3. Роль `db`: добавьте роль с PostgreSQL на `node2` (`roles = ["web", "db"]`) и проверьте, что конфигурация и тесты принимают новую группу.
4. Шифрование состояния есть в OpenTofu, но не в Terraform: изучите блок `encryption` в документации и зашифруйте состояние паролем.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `tofu: command not found` или `Failed to query available provider packages` | Не выполнен `setup-local.sh` или нет файла `~/.tofurc`: запустите скрипт ещё раз |
| `permission denied` при обращении к Docker | Пользователь не в группе `docker` в текущем сеансе: выйдите и подключитесь снова |
| `port is already allocated` | Порт занят другим контейнером: `docker ps`; задайте другой: `-var gateway_port=8190` |
| Шлюз отвечает `502 Bad Gateway` | Балансировщик ещё не настроен: выполните `ansible-playbook site.yml` |
| `curl $LB` — ошибка адреса | Переменная пустая (новый терминал): `LB=http://192.168.56.10:8090` |
| `Error acquiring the state lock` | Другой процесс держит блокировку. Завершите его: в backend `pg` блокировка снимается вместе с соединением |
| `Module not found: module.network` в `tofu test` | После задания 4.4 имя модуля нужно исправить и в `tests/servers.tftest.hcl` |
| `UNREACHABLE` в Ansible | Узел выключен: на сервере проверьте `Get-VM devops-*` и запустите `Start-VM devops-node1,devops-node2` |
