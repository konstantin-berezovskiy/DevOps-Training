"""Модуль 4. Terraform — слайды. Запуск:
python3 module4.py <шаблон AZ-401 .pptx> <выходной .pptx>
"""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "tools"))
from deck import Deck

d = Deck(sys.argv[1], "Модуль 4. Terraform")

d.title("Модуль 4. Инфраструктура как код с Terraform",
        "DevOps для инженеров. Базовый уровень",
        notes="В модуле 3 мы настраивали готовые серверы. Теперь научимся создавать сами серверы, сети и облачные сервисы из кода. "
              "После этого модуля у нас есть все звенья цепочки итоговой работы: Terraform → Ansible → Docker → Kubernetes.")

d.objectives("Цели модуля", "После изучения модуля вы сможете:", [
    "Объяснить принципы инфраструктуры как кода и место Terraform среди инструментов",
    "Описывать ресурсы Azure на языке HCL и пройти цикл init → plan → apply → destroy",
    "Использовать переменные, выходные значения, источники данных и модули",
    "Хранить состояние удалённо и понимать, зачем нужна блокировка",
    "Обнаруживать и устранять дрейф конфигурации",
], notes="Все цели отрабатываются в ЛР 4 в вашей группе ресурсов Azure через управляемое удостоверение рабочей VM.")

d.table("План модуля", "8 академических часов: 3 теории + 5 практики", ["Блок", "Содержание", "Время"], [
    ["1. Инфраструктура как код", "Декларативный подход, Terraform, Bicep, ARM", "20 мин"],
    ["2. Основы Terraform", "Провайдеры, HCL, ресурсы, рабочий цикл", "40 мин"],
    ["3. Конфигурация", "Переменные, locals, outputs, data, выражения", "35 мин"],
    ["4. Состояние", "tfstate, удалённый backend, блокировка, дрейф", "30 мин"],
    ["5. Модули и практики", "Модули, moved, import, структура проекта", "10 мин"],
    ["ЛР 4", "Сеть, VM, ACR, модуль, состояние в Azure Storage", "5 ак. ч."],
], col_w=[3.0, 7.05, 2.0], notes="День 4. Блоки 1–2 и задания 0–1; блок 3 и задания 2–3; блоки 4–5 и задания 4–6.")

# ---------------- IaC ----------------
d.section("Инфраструктура как код", "Описание инфраструктуры вместо кликов в портале")

d.cards("Зачем инфраструктура как код", None, [
    ("Повтор", "Одинаковые среды dev, test и prod из одного описания"),
    ("Ревью и история", "Изменения инфраструктуры проходят pull request, как код приложения"),
    ("Скорость", "Новая среда за минуты; удаление — одной командой, без забытых ресурсов"),
    ("Описание", "Код и есть актуальное описание того, что развёрнуто"),
], numbered=True, notes="Свяжите с модулем 3: Ansible убрал «снежинки» на уровне ОС, Terraform убирает их на уровне облака.")

d.table("Инструменты IaC для Azure", None, ["Инструмент", "Язык", "Облака", "Состояние"], [
    ["Terraform / OpenTofu", "HCL", "Любые (тысячи провайдеров)", "Файл состояния (tfstate)"],
    ["Bicep", "Bicep → ARM JSON", "Только Azure", "Не нужно: состояние в Azure"],
    ["ARM-шаблоны", "JSON", "Только Azure", "Не нужно"],
    ["Pulumi", "C#, Python, TS, Go", "Любые", "Файл или сервис состояния"],
    ["Ansible (azure.azcollection)", "YAML", "Любые", "Нет, проверка при каждом запуске"],
], col_w=[3.4, 2.6, 3.4, 2.65], notes="Демо галереи Trainer Demo Deploy написаны на Bicep и azd. Bicep хорош для чистого Azure; "
    "Terraform — когда нужны разные облака и сервисы (GitHub, DNS, Kubernetes) одним инструментом. "
    "Дополнительное задание ЛР 4 — переписать Bicep демо AZD-ACI-Demo на Terraform. OpenTofu — открытый форк Terraform с совместимым языком.")

d.two_col("Декларативно и императивно", "Скрипт az CLI против конфигурации Terraform",
    ("Скрипт (az, PowerShell)", ["Последовательность команд «создай»", "Повторный запуск — ошибка «уже существует»", "Изменение — новый скрипт", "Удаление — ещё один скрипт"]),
    ("Terraform", ["Описание желаемого состояния", "Повторный apply ничего не меняет", "Изменение — правка конфигурации, Terraform вычислит разницу", "terraform destroy удаляет всё созданное"]),
    notes="Стенд курса создаётся скриптом az CLI — это сознательный выбор для простоты. Покажите на нём, сколько кода уходит на проверки и повторы, которые Terraform делает сам.")

# ---------------- Основы ----------------
d.section("Основы Terraform", "Провайдеры, ресурсы, рабочий цикл")

d.process("Как работает Terraform", None, [
    ("Конфигурация", "Файлы .tf на HCL"),
    ("Провайдер", "Плагин azurerm: язык → API Azure"),
    ("Состояние", "tfstate: что уже создано"),
    ("План", "Разница между кодом и состоянием"),
    ("Apply", "Вызовы API в нужном порядке"),
], caption="Порядок создания Terraform вычисляет сам по ссылкам между ресурсами",
   notes="Провайдеры скачиваются из реестра при terraform init. Версии фиксируются в .terraform.lock.hcl — этот файл коммитят в Git.")

d.code("Провайдер и ресурсы", "versions.tf и main.tf", """terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
  }
}

provider "azurerm" {
  features {}
}

resource "azurerm_virtual_network" "this" {   # тип и имя в коде
  name                = "lab4-vnet"           # имя в Azure
  resource_group_name = "devops-t01-lab-rg"
  location            = "westeurope"
  address_space       = ["10.40.0.0/16"]
}""", side=[
    "Блок resource \"тип\" \"имя\" { аргументы }",
    "Адрес ресурса: azurerm_virtual_network.this",
    "Ссылка на атрибут: azurerm_virtual_network.this.id",
    "~> 5.0 — любая 5.x, но не 6.0",
], notes="Документация провайдера на registry.terraform.io — главный справочник: аргументы и атрибуты каждого ресурса.")

d.code("Рабочий цикл", None, """$ terraform init        # провайдеры, модули, backend
$ terraform fmt         # форматирование
$ terraform validate    # синтаксис и типы
$ terraform plan -out=tfplan
  + create   ~ update in-place   - destroy   -/+ replace
  Plan: 4 to add, 0 to change, 0 to destroy.
$ terraform apply tfplan
$ terraform output
$ terraform state list
$ terraform destroy""", side=[
    "plan ничего не меняет — читайте его всегда",
    "-/+ replace: ресурс будет пересоздан!",
    "apply сохранённого плана — без сюрпризов",
    "destroy удаляет всё, что в состоянии",
], notes="Главное правило: перед apply внимательно читать план, особенно строки replace и destroy. В CI план публикуют в pull request для ревью.")

d.bullets("Аутентификация в Azure", "Как провайдер azurerm получает доступ", [
    "Azure CLI: az login — удобно на ноутбуке разработчика",
    "Управляемое удостоверение (MSI): VM или агент CI без секретов",
    "Сервисный принципал с секретом или сертификатом",
    "OIDC (workload identity) из GitHub Actions и Azure DevOps",
    "Права — по принципу минимума: Contributor только на нужную группу",
], visual=("code", "# В ЛР 4 (задаёт стенд)\nexport ARM_USE_MSI=true\nexport ARM_SUBSCRIPTION_ID=...\n\nprovider \"azurerm\" {\n  features {}\n  resource_provider_registrations\n    = \"none\"\n}"),
   notes="На стенде у рабочей VM системное удостоверение с ролью Contributor на группу -lab-rg. Поэтому группу ресурсов создать нельзя — "
         "читаем существующую через data. resource_provider_registrations = none нужен, т.к. регистрация поставщиков требует прав на подписку.")

# ---------------- Конфигурация ----------------
d.section("Конфигурация", "Переменные, выходные значения, источники данных")

d.code("Переменные", "variables.tf и terraform.tfvars", """variable "prefix" {
  description = "Префикс имён ресурсов"
  type        = string
  default     = "lab4"
  validation {
    condition     = can(regex("^[a-z0-9]{2,8}$", var.prefix))
    error_message = "Префикс: 2-8 строчных букв или цифр."
  }
}

# terraform.tfvars
prefix       = "lab4"
allowed_cidr = "20.61.184.71/32"

# Также: -var prefix=x, export TF_VAR_prefix=x""", side=[
    "Типы: string, number, bool, list, map, object",
    "validation ловит ошибки до обращения к Azure",
    "sensitive = true скрывает значение в выводе",
    "Секреты не храните в tfvars в Git",
], notes="Порядок приоритета: -var и -var-file > *.auto.tfvars > terraform.tfvars > TF_VAR_* > default.")

d.cards("Другие блоки конфигурации", None, [
    ("locals", ["Вычисляемые значения", "name = \"${var.prefix}-${random_string.suffix.result}\"", "Убирают повторы"]),
    ("data", ["Чтение существующих ресурсов", "data.azurerm_resource_group.lab", "Без создания и удаления"]),
    ("output", ["Результаты после apply", "IP VM, адрес ACR", "Вход для других систем (Ansible)"]),
], notes="В итоговой работе outputs Terraform превращаются в инвентарь Ansible — так звенья цепочки соединяются.")

d.code("Выражения и функции", "terraform console", """> cidrsubnet("10.40.0.0/16", 8, 1)
"10.40.1.0/24"
> [for p in [22, 80] : "allow-${p}"]
["allow-22", "allow-80"]

# dynamic-блок: правило NSG на каждый порт
dynamic "security_rule" {
  for_each = { for i, port in var.allowed_ports : port => i }
  content {
    name     = "allow-${security_rule.key}"
    priority = 100 + security_rule.value * 10
    ...
  }
}""", side=[
    "Интерполяция ${...} в строках",
    "for-выражения и условия a ? b : c",
    "count и for_each — несколько экземпляров",
    "templatefile() — cloud-init с переменными",
], notes="Не увлекайтесь сложными выражениями: конфигурация должна читаться. В ЛР — dynamic для правил NSG и templatefile для cloud-init.")

# ---------------- Состояние ----------------
d.section("Состояние", "Как Terraform помнит, что он создал")

d.bullets("Файл состояния (tfstate)", "Связь между кодом и реальными ресурсами", [
    "Соответствие адресов в коде и идентификаторов в Azure",
    "Атрибуты ресурсов, в том числе секреты — в открытом виде",
    "По умолчанию — локальный файл terraform.tfstate",
    "Нельзя коммитить в Git и редактировать вручную",
    "Работа с состоянием: terraform state list / show / mv / rm",
], visual=("stat", "tfstate", "Потеряли состояние — Terraform «забыл» о ресурсах и попытается создать их заново"),
   notes="Спросите: что будет, если два инженера одновременно сделают apply со своими локальными копиями состояния? Ответ ведёт к удалённому backend.")

d.code("Удалённое состояние в Azure Storage", "backend.tf", """terraform {
  backend "azurerm" {
    resource_group_name  = "devops-t01-lab-rg"
    storage_account_name = "tfstate12345678"
    container_name       = "tfstate"
    key                  = "lab4.terraform.tfstate"
    use_msi              = true
  }
}

$ terraform init -migrate-state""", side=[
    "Общее состояние для команды и CI",
    "Блокировка на время apply (lease на blob)",
    "Версионирование и soft delete хранилища",
    "Доступ к хранилищу = доступ к секретам",
], notes="Хранилище состояния создают отдельно (скриптом или отдельной конфигурацией) — курица и яйцо. В ЛР создаём его az CLI в задании 5.")

d.two_col("Дрейф конфигурации", "Когда реальность расходится с кодом",
    ("Как обнаружить", ["terraform plan показывает изменения, хотя код не менялся", "plan -detailed-exitcode: код 2 — есть разница", "Регулярный plan в CI по расписанию", "terraform plan -refresh-only — только чтение"]),
    ("Что делать", ["Вернуть ресурс к коду: terraform apply", "Изменение правильное — внести его в код", "Ресурс создан вручную — блок import", "Запретить ручные правки: политики, RBAC"]),
    notes="В ЛР слушатели меняют тег сети через az CLI и видят дрейф в плане. Свяжите с идемпотентностью Ansible: та же идея на другом уровне.")

# ---------------- Модули ----------------
d.section("Модули и практики", "Повторное использование и структура проекта")

d.code("Модули", "Своя библиотека строительных блоков", """modules/network/
├── main.tf        # vnet, subnet, nsg
├── variables.tf   # входы
└── outputs.tf     # subnet_id, vnet_id

module "network" {
  source        = "./modules/network"
  name          = local.name
  address_space = var.address_space
  allowed_ports = [22, 80]
  ...
}

subnet_id = module.network.subnet_id""", side=[
    "Источник: папка, Git, реестр модулей",
    "Azure Verified Modules — готовые модули Microsoft",
    "Версии внешних модулей фиксируйте",
    "Перенос в модуль — через блоки moved",
], notes="Без moved Terraform решит, что старые ресурсы надо удалить, а новые — создать: для сети с VM это авария. В ЛР слушатели сначала видят такой план, затем исправляют его.")

d.code("moved и import", "Рефакторинг без пересоздания", """moved {
  from = azurerm_subnet.this
  to   = module.network.azurerm_subnet.this
}
# plan: azurerm_subnet.this has moved to
#       module.network.azurerm_subnet.this

import {
  to = azurerm_public_ip.manual
  id = "/subscriptions/.../publicIPAddresses/manual-ip"
}
# plan: 1 to import""", side=[
    "moved — переименование в состоянии",
    "import — взять под управление существующий ресурс",
    "Оба блока проверяются в plan до применения",
    "После применения блоки можно удалить",
], notes="Раньше это делали командами terraform state mv и terraform import. Блоки в коде лучше: они проходят ревью и выполняются в CI.")

d.cards("Практики работы с Terraform", None, [
    ("Код", ["fmt и validate в CI", "Версии провайдеров и lock-файл в Git", "Небольшие конфигурации на среду"]),
    ("Безопасность", ["Без секретов в коде и tfvars", "Минимальные права для CI", "Сканеры: tflint, checkov, trivy"]),
    ("Процесс", ["plan в pull request, apply после ревью", "Удалённое состояние с блокировкой", "Регулярная проверка дрейфа"]),
], notes="Эти практики переходят в итоговую работу и в реальные проекты. HCP Terraform / Terraform Enterprise или Azure DevOps / GitHub Actions — где запускать plan и apply.")

# ---------------- ЛР и итоги ----------------
d.section("Лабораторная работа 4", "Управление инфраструктурой Azure с помощью Terraform")

d.process("ЛР 4: что предстоит сделать", "5 академических часов, ваша группа ресурсов Azure", [
    ("Сеть", "init, plan, apply; data и locals"),
    ("Переменные", "validation, outputs, console"),
    ("VM и ACR", "cloud-init с nginx, push образа"),
    ("Модуль", "modules/network и moved"),
    ("Состояние", "Azure Storage, дрейф, destroy"),
], caption="Не забудьте terraform destroy в конце работы: ресурсы Azure платные",
   notes="Перед ЛР проверьте у всех az login --identity и terraform version. Если apply падает с AuthorizationFailed — скорее всего, кто-то пытается создать группу ресурсов.")

d.quiz("Проверка знаний (1/3)", "Какая команда показывает изменения, не внося их в инфраструктуру?", [
    "terraform apply",
    "terraform init",
    "terraform plan",
    "terraform output",
], notes="Правильный ответ: В.")

d.quiz("Проверка знаний (2/3)", "Зачем хранить состояние Terraform в удалённом backend (например, Azure Storage)?", [
    "Чтобы ускорить скачивание провайдеров",
    "Для совместной работы и блокировки от одновременных изменений",
    "Чтобы не писать блок provider",
    "Чтобы шифровать код конфигурации",
], notes="Правильный ответ: Б.")

d.quiz("Проверка знаний (3/3)", "Ресурсы перенесли из корня в модуль. Как избежать их пересоздания?", [
    "Выполнить terraform destroy и apply",
    "Удалить файл состояния",
    "Добавить блоки moved со старым и новым адресом",
    "Переименовать ресурсы в Azure вручную",
], notes="Правильный ответ: В.")

d.cards("Итоги модуля", None, [
    ("Принципы", "Инфраструктура как код, декларативность, план перед применением"),
    ("Язык", "Провайдеры, ресурсы, data, переменные, outputs, модули"),
    ("Состояние", "tfstate, удалённый backend, блокировка, дрейф, moved и import"),
    ("Дальше", "Итоговая работа: Terraform → Ansible → Docker → Kubernetes"),
], numbered=True, notes="Убедитесь, что все выполнили terraform destroy и удалили учётную запись хранения.")

d.save(sys.argv[2])
print("slides:", d.n)
