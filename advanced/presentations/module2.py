"""Модуль 2. Инфраструктура как код: Terraform и Ansible — слайды. Запуск:
python module2.py <шаблон AZ-401 .pptx> <выходной .pptx>
"""
from _common import new_deck, save

d = new_deck("Модуль 2. Terraform и Ansible")

d.title("Модуль 2. Инфраструктура как код",
        "Terraform создаёт, Ansible настраивает",
        notes="Базовые конструкции Terraform и Ansible слушатели знают по базовому курсу. Здесь акцент на совместной работе, модулях, состоянии, "
              "тестах и связке двух инструментов в одну автоматизацию.")

d.objectives("Цели модуля", "После изучения модуля вы сможете:", [
    "Объяснить принципы IaC и разделение ответственности Terraform и Ansible",
    "Писать модули Terraform с for_each, проверками и выводами",
    "Хранить состояние в удалённом backend и работать с дрейфом",
    "Тестировать конфигурацию командой terraform test",
    "Строить роли Ansible с шаблонами, обработчиками и rolling update",
    "Передавать инвентарь из Terraform в Ansible",
])

d.table("План модуля", "8 академических часов: 3 теории + 5 практики", ["Блок", "Содержание", "Время"], [
    ["1. Принципы IaC", "Декларативность, идемпотентность, неизменяемая инфраструктура, GitOps", "25 мин"],
    ["2. Terraform глубже", "Модули, for_each, проверки, состояние, импорт, тесты", "70 мин"],
    ["3. Ansible глубже", "Роли, шаблоны Jinja2, обработчики, serial, теги, Vault", "45 мин"],
    ["4. Связка инструментов", "Инвентарь из Terraform, provisioner, конвейер", "15 мин"],
    ["ЛР 2", "Веб-серверы и балансировщик в Azure: Terraform + Ansible", "5 ак. ч."],
], col_w=[3.3, 6.75, 2.0])

d.section("Принципы инфраструктуры как кода", None)

d.cards("Принципы IaC", None, [
    ("Декларативность", "Описываем желаемое состояние, инструмент вычисляет действия"),
    ("Идемпотентность", "Повторный запуск без изменений ничего не меняет"),
    ("Версионирование", "Вся инфраструктура — в Git, изменения — через ревью"),
    ("Неизменяемость", "Не чиним сервер руками, а пересоздаём из кода"),
    ("Тестируемость", "Проверки, тесты, план до применения"),
    ("Повторяемость", "dev, test и prod из одного кода с разными переменными"),
], numbered=True, notes="Главный враг IaC — ручные изменения в консоли: они создают дрейф и «снежинки».")

d.two_col("Terraform и Ansible", "Кто за что отвечает",
    ("Terraform: provisioning", ["Облачные ресурсы: сети, VM, балансировщики, БД, DNS", "Граф зависимостей и план", "Состояние — карта код ↔ ресурсы", "Удаление того, чего больше нет в коде"]),
    ("Ansible: configuration", ["ОС и ПО внутри серверов", "Последовательность шагов, оркестрация", "Без состояния: каждый раз проверяет факты", "Шаблоны конфигов, перезапуск служб"]),
    notes="Пересечение есть (у Ansible есть облачные модули, у Terraform — cloud-init), но лучше держать границу: Terraform — «железо», Ansible — «софт».")

d.process("Общий поток", None, [
    ("Git", "Код Terraform и Ansible, ревью"),
    ("terraform plan", "Что изменится"),
    ("terraform apply", "Серверы, сеть, IP"),
    ("inventory.ini", "Terraform пишет инвентарь"),
    ("ansible-playbook", "Настройка серверов"),
], caption="В ЛР 2 apply вызывает Ansible автоматически (terraform_data + local-exec)")

d.section("Terraform глубже", "Модули, состояние, тесты")

d.code("Модули и for_each", "Карта серверов -> группы Ansible", """variable "servers" {
  type = map(object({
    address = string
    roles   = list(string)
  }))
  default = {
    node1 = { address = "10.10.1.11", roles = ["web", "lb"] }
    node2 = { address = "10.10.1.12", roles = ["web"] }
  }
}

locals {
  groups = { for role in distinct(flatten(
               [for s in values(var.servers) : s.roles])) :
    role => sort([for n, s in var.servers : n
                  if contains(s.roles, role)]) }
}

module "vm" {                 # в облаке: модуль на каждый сервер
  source   = "./modules/linux-vm"
  for_each = var.servers
}""", side=[
    "for_each по map: ключ — стабильный адрес module.vm[\"node1\"]",
    "count — по индексу: удаление из середины сдвигает всё",
    "for + flatten строят группы Ansible из карты",
    "В ЛР 2 серверы — узлы стенда, Terraform создаёт сеть и описывает их",
], size=11)

d.code("Проверки", "validation, precondition, check", """variable "servers" {
  validation {
    condition = alltrue([for s in values(var.servers) :
      alltrue([for r in s.roles : contains(["web", "lb", "db"], r)])])
    error_message = "Роли сервера: web, lb или db."
  }
  validation {
    condition = length([for s in values(var.servers) : s
                        if contains(s.roles, "lb")]) == 1
    error_message = "Роль lb должна быть ровно у одного сервера."
  }
}

resource "azurerm_linux_virtual_machine" "this" {
  lifecycle {
    precondition {            # условие на ресурс
      condition     = startswith(var.size, "Standard_B")
      error_message = "Только серия B."
    }
  }
}

check "lb_responds" {
  data "http" "lb" { url = "${local.lb_url}/health" }
  assert {
    condition     = data.http.lb.status_code == 200
    error_message = "Балансировщик не отвечает"
  }
}""", side=[
    "validation — входные переменные",
    "precondition / postcondition — ресурсы и данные",
    "check — проверка работающей системы, не останавливает apply",
], size=11)

d.table("Состояние Terraform", None, ["Вопрос", "Решение"], [
    ["Где хранить", "Удалённый backend: azurerm (Blob), s3, gcs, HTTP, Terraform Cloud"],
    ["Блокировка", "Lease на blob в Azure: второй apply ждёт"],
    ["Секреты в состоянии", "Шифрование хранилища, доступ по RBAC, sensitive, ephemeral"],
    ["Перенос", "terraform init -migrate-state"],
    ["Разделение", "Отдельное состояние на окружение/компонент, workspaces"],
    ["Аварии", "Версионирование blob, terraform state pull/push"],
], col_w=[3.2, 8.85], notes="Состояние в ЛР 2: учётная запись хранения создаётся отдельной конфигурацией state/, потом основное состояние переносится в неё.")

d.table("Работа с состоянием и дрейфом", None, ["Команда", "Назначение"], [
    ["terraform plan -refresh-only", "Показать дрейф: чем реальность отличается от состояния"],
    ["terraform apply -replace=ADDR", "Пересоздать ресурс (вместо устаревшего taint)"],
    ["import { to = ... id = ... }", "Взять под управление существующий ресурс, генерация кода -generate-config-out"],
    ["moved { from = ... to = ... }", "Переименование без пересоздания"],
    ["removed { from = ... }", "Убрать из управления, не удаляя ресурс"],
    ["terraform state list / show", "Что лежит в состоянии"],
], col_w=[4.3, 7.75], notes="Блоки import/moved/removed в коде лучше команд state: проходят ревью и видны в плане.")

d.code("terraform test", "Модульные тесты без облака", """mock_provider "azurerm" {}

override_module {
  target  = module.network
  outputs = { nsg_name = "nsg" }
}

run "scale_out" {
  command = apply
  variables {
    servers = {
      node1       = { address = "10.10.1.11", roles = ["web", "lb"] }
      node2       = { address = "10.10.1.12", roles = ["web"] }
      workstation = { address = "10.10.1.10", roles = ["web"] } }
  }
  assert {
    condition     = length(local.groups["web"]) == 3
    error_message = "В группе web должно быть 3 сервера"
  }
}

run "reject_bad_role" {
  command = plan
  variables { servers = { x = { address = "10.0.0.1", roles = ["cache"] } } }
  expect_failures = [var.servers]
}""", side=[
    "Файлы *.tftest.hcl в tests/",
    "mock_provider — без учётных данных",
    "override_module — подмена выводов",
    "expect_failures — негативные тесты",
    "Запуск в CI до plan",
], size=11)

d.section("Ansible глубже", "Роли, шаблоны, обработчики")

d.code("Структура роли", None, """roles/
  web/
    defaults/main.yml     # переменные по умолчанию
    tasks/main.yml        # задачи
    handlers/main.yml     # reload nginx
    templates/index.html.j2
  lb/
    tasks/main.yml
    templates/lb.conf.j2
site.yml
group_vars/all.yml
ansible.cfg""", side=[
    "defaults — самый низкий приоритет переменных",
    "handlers запускаются один раз в конце, по notify",
    "Роли переиспользуются и публикуются в Galaxy / коллекциях",
    "ansible-lint и molecule — проверки ролей",
])

d.code("Шаблон Jinja2 с данными инвентаря", "Балансировщик знает все веб-серверы", """upstream lab2_web {
{% for host in groups['web'] %}
    server {{ hostvars[host].private_ip }}:{{ web_port }};
{% endfor %}
}
server {
    listen {{ lb_port }};
    location / {
        proxy_pass http://lab2_web;
        add_header X-Upstream $upstream_addr always;
    }
}""", side=[
    "groups и hostvars — данные всего инвентаря",
    "Добавили сервер в Terraform → он сам попал в upstream",
    "Перед reload — nginx -t",
])

d.code("Rolling update", "Обновление без простоя", """- hosts: web
  serial: 1                  # по одному серверу
  max_fail_percentage: 0     # ошибка — стоп
  roles: [web]

# roles/web/tasks/main.yml (фрагмент)
- name: Проверить, что версия выкатилась
  ansible.builtin.uri:
    url: "http://{{ private_ip }}/"
    return_content: true
  register: page
  failed_when: app_version not in page.content""", side=[
    "serial: 1 или '30%'",
    "Пока один сервер обновляется, остальные обслуживают",
    "Проверка после каждого сервера",
    "ansible-playbook --check --diff — предпросмотр",
])

d.table("Ещё полезное в Ansible", None, ["Возможность", "Зачем"], [
    ["Теги: --tags, --skip-tags", "Запуск части плейбука"],
    ["ansible-vault", "Шифрование секретов в репозитории"],
    ["Динамический инвентарь (azure_rm)", "Хосты по тегам облака без файла"],
    ["Коллекции, requirements.yml", "Зависимости: community.docker, azure.azcollection"],
    ["callback profile_tasks", "Время каждой задачи"],
    ["ansible-lint, molecule", "Статическая проверка и тесты ролей"],
], col_w=[4.6, 7.45])

d.section("Связка Terraform и Ansible", None)

d.code("Инвентарь из Terraform", "templatefile + local_file + terraform_data", """resource "local_file" "inventory" {
  filename = "${path.module}/../ansible/inventory.ini"
  content  = templatefile("templates/inventory.ini.tftpl", {
    groups = local.groups, servers = var.servers })
}

resource "terraform_data" "ansible" {
  count            = var.run_ansible ? 1 : 0
  triggers_replace = [sha1(local_file.inventory.content)]
  provisioner "local-exec" {
    working_dir = "../ansible"
    command     = "ansible all -m ping && ansible-playbook site.yml"
  }
}""", side=[
    "Инвентарь всегда соответствует инфраструктуре",
    "Изменился состав — Ansible запускается заново",
    "В конвейере чаще отдельные задания: terraform → ansible",
], size=12)

d.process("ЛР 2: что предстоит сделать", "5 академических часов, песочница Azure и узлы стенда", [
    ("Terraform", "Сеть, NSG, карта серверов"),
    ("Ansible", "Роли common, web, lb на node1/node2"),
    ("Изменения", "Третий сервер, rolling update"),
    ("Состояние", "Backend, moved, import, дрейф"),
    ("Тесты", "terraform test на mock, destroy"),
], caption="Новые VM не создаются: веб-серверы — node1 и node2 (порты 8081/8082), Terraform строит для них инвентарь",
   notes="Перед ЛР проверьте az login --identity, terraform version и ssh node1/node2. В конце — cleanup.yml, terraform destroy и удаление учётной записи хранения.")

d.quiz("Проверка знаний (1/3)", "Почему для набора серверов лучше for_each по map, а не count?", [
    "for_each быстрее создаёт ресурсы",
    "Адреса по ключам стабильны: удаление одного не сдвигает остальные",
    "count не поддерживается в модулях",
    "for_each не требует состояния",
], notes="Правильный ответ: Б.")

d.quiz("Проверка знаний (2/3)", "Как Terraform показывает, что ресурс изменили вручную в портале?", [
    "terraform fmt",
    "terraform validate",
    "terraform plan -refresh-only",
    "terraform output",
], notes="Правильный ответ: В.")

d.quiz("Проверка знаний (3/3)", "Что делает serial: 1 в плейбуке?", [
    "Выполняет задачи на всех хостах параллельно",
    "Обрабатывает хосты по одному — rolling update",
    "Запускает только первую задачу",
    "Отключает обработчики",
], notes="Правильный ответ: Б.")

d.cards("Итоги модуля", None, [
    ("Terraform", "Модули, for_each, проверки, тесты"),
    ("Состояние", "Удалённый backend, блокировка, дрейф, import/moved"),
    ("Ansible", "Роли, шаблоны, обработчики, rolling update"),
    ("Связка", "Инвентарь из Terraform, один запуск — готовая система"),
], numbered=True, notes="Следующий модуль: CI/CD в GitLab — автоматизируем сборку и развёртывание приложения.")

save(d)
