# ЛР 4. Управление инфраструктурой Azure с помощью Terraform

**Время:** 5 академических часов · **Стенд:** `workstation`, ваша группа ресурсов в Azure `$LAB_RESOURCE_GROUP` · **Модуль:** 4. Terraform

## Цели

После выполнения работы вы сможете:

- подключить провайдер `azurerm` и пройти цикл `init → plan → apply → destroy`;
- описывать ресурсы, переменные с проверкой, локальные значения и выходные значения;
- развернуть в Azure сеть, Linux VM с cloud-init и реестр контейнеров;
- вынести часть конфигурации в модуль и перенести ресурсы без пересоздания (`moved`);
- хранить состояние в Azure Storage;
- обнаружить и устранить дрейф конфигурации.

## Что будет создано

```text
$LAB_RESOURCE_GROUP (уже существует)
 ├── lab4-xxxxx-vnet  10.40.0.0/16
 │     └── default    10.40.1.0/24 ── lab4-xxxxx-nsg (22, 80 только с IP workstation)
 ├── lab4-xxxxx-pip   публичный IP
 ├── lab4-xxxxx-nic
 ├── lab4-xxxxx-vm    Ubuntu 24.04, B2s, nginx через cloud-init
 ├── acrlab4xxxxx     Azure Container Registry (Basic)
 └── tfstatexxxxxxxx  учётная запись хранения для состояния (задание 5)
```

!!! warning "Ресурсы в Azure стоят денег"
    VM B2s, реестр Basic и публичный IP вместе стоят около 0,06 USD/ч. Обязательно выполните `terraform destroy` в задании 6.

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка: вход в Azure | 10 мин |
| 1 | Первая конфигурация: сеть | 45 мин |
| 2 | Переменные, проверки и выходные значения | 30 мин |
| 3 | Виртуальная машина и реестр | 50 мин |
| 4 | Модуль и перенос ресурсов | 40 мин |
| 5 | Удалённое состояние в Azure Storage | 25 мин |
| 6 | Дрейф и удаление | 25 мин |

Эталонное решение лежит в папке курса `labs/lab4`.

---

## Задание 0. Подготовка: вход в Azure

Рабочая VM имеет **управляемое удостоверение** с ролью Contributor только на вашу группу ресурсов. Пароли и ключи для Azure не нужны.

```bash
env | grep -E "LAB_RESOURCE_GROUP|ARM_"
az login --identity -o none
az group show -n $LAB_RESOURCE_GROUP -o table
terraform version
```

Переменные `ARM_USE_MSI=true` и `ARM_SUBSCRIPTION_ID` задал стенд: провайдер `azurerm` прочитает их сам. Имя группы передадим в Terraform через переменную окружения `TF_VAR_<имя>`:

```bash
echo 'export TF_VAR_resource_group_name=$LAB_RESOURCE_GROUP' >> ~/.bashrc
source ~/.bashrc
mkdir -p ~/labs/lab4 && cd ~/labs/lab4
```

!!! success "Проверка задания 0"
    `az group show` выводит вашу группу ресурсов, `terraform version` — версию 1.9 или новее.

---

## Задание 1. Первая конфигурация: сеть

### 1.1. Провайдеры

```hcl title="versions.tf"
terraform {
  required_version = ">= 1.9"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    random  = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

# Вход через управляемое удостоверение рабочей VM:
# переменные окружения ARM_USE_MSI=true и ARM_SUBSCRIPTION_ID задал стенд.
provider "azurerm" {
  features {}
  # У удостоверения есть права только на свою группу ресурсов,
  # поэтому провайдер не должен регистрировать поставщиков ресурсов в подписке.
  resource_provider_registrations = "none"
}
```

### 1.2. Переменные

```hcl title="variables.tf"
variable "resource_group_name" {
  description = "Группа ресурсов-песочница слушателя (переменная окружения LAB_RESOURCE_GROUP)"
  type        = string
}

variable "prefix" {
  description = "Префикс имён ресурсов"
  type        = string
  default     = "lab4"
}

variable "address_space" {
  description = "Адресное пространство сети"
  type        = string
  default     = "10.40.0.0/16"
}

variable "allowed_cidr" {
  description = "Откуда разрешён доступ к VM по SSH и HTTP (внешний IP рабочей VM, /32)"
  type        = string
}

variable "tags" {
  type = map(string)
  default = {
    course = "devops-basic"
    lab    = "lab4"
  }
}
```

### 1.3. Ресурсы

Группу ресурсов создавать нельзя (нет прав), поэтому читаем существующую через **источник данных** (`data`):

```hcl title="main.tf"
data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

locals {
  name     = "${var.prefix}-${random_string.suffix.result}"
  location = data.azurerm_resource_group.lab.location
}

resource "azurerm_virtual_network" "this" {
  name                = "${local.name}-vnet"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  name                 = "default"
  resource_group_name  = data.azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [cidrsubnet(var.address_space, 8, 1)]
}

resource "azurerm_network_security_group" "this" {
  name                = "${local.name}-nsg"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  tags                = var.tags

  dynamic "security_rule" {
    for_each = { for i, port in [22, 80] : port => i }
    content {
      name                       = "allow-${security_rule.key}"
      priority                   = 100 + security_rule.value * 10
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_range     = tostring(security_rule.key)
      source_address_prefix      = var.allowed_cidr
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  subnet_id                 = azurerm_subnet.this.id
  network_security_group_id = azurerm_network_security_group.this.id
}
```

Значения переменных задайте в файле `terraform.tfvars`. Внешний адрес, с которого `workstation` выходит в интернет, нужен, чтобы открыть доступ к будущей VM только с неё. На стенде это адрес NAT-шлюза, а не публичный IP самой `workstation`, поэтому узнаём его запросом к api.ipify.org:

```bash
cat > terraform.tfvars <<EOF
prefix       = "lab4"
allowed_cidr = "$(curl -s https://api.ipify.org)/32"
EOF
cat terraform.tfvars
```

### 1.4. Цикл init → plan → apply

```bash
terraform init          # скачивает провайдеры в .terraform/, создаёт .terraform.lock.hcl
terraform fmt           # форматирование
terraform validate      # проверка синтаксиса и типов
terraform plan -out=tfplan
```

Прочитайте план: `+` — создать, `~` — изменить, `-` — удалить, `-/+` — пересоздать. Значения `(known after apply)` станут известны только после создания.

```bash
terraform apply tfplan
terraform state list
terraform state show azurerm_virtual_network.this
az resource list -g $LAB_RESOURCE_GROUP -o table
```

Запустите `terraform plan` ещё раз: *No changes* — инфраструктура совпадает с конфигурацией.

!!! question "Подумайте"
    Откройте `terraform.tfstate`. Что в нём хранится и почему этот файл нельзя коммитить в Git и редактировать вручную?

!!! success "Проверка задания 1"
    `terraform state list` показывает 5 ресурсов и источник данных, повторный `plan` сообщает *No changes*.

---

## Задание 2. Переменные, проверки и выходные значения

### 2.1. Проверка значения

Добавьте в переменную `prefix` блок `validation`:

```hcl title="variables.tf (фрагмент)"
variable "prefix" {
  description = "Префикс имён ресурсов"
  type        = string
  default     = "lab4"

  validation {
    condition     = can(regex("^[a-z0-9]{2,8}$", var.prefix))
    error_message = "Префикс: 2-8 строчных латинских букв или цифр."
  }
}
```

```bash
terraform plan -var prefix=BAD_PREFIX     # ошибка с вашим сообщением
```

### 2.2. Выходные значения

```hcl title="outputs.tf"
output "vnet_name" {
  value = azurerm_virtual_network.this.name
}

output "subnet_prefix" {
  value = azurerm_subnet.this.address_prefixes[0]
}
```

```bash
terraform apply           # изменений в инфраструктуре нет, появятся outputs
terraform output
terraform output -raw vnet_name
```

### 2.3. Консоль выражений

```bash
terraform console
> cidrsubnet(var.address_space, 8, 2)
> upper(local.name)
> [for p in [22, 80, 443] : "allow-${p}"]
> exit
```

!!! success "Проверка задания 2"
    Неверный префикс отклоняется с вашим сообщением, `terraform output` выводит имя сети и префикс подсети.

---

## Задание 3. Виртуальная машина и реестр

### 3.1. Сценарий cloud-init

```bash
mkdir -p templates
```

```yaml title="templates/cloud-init.yaml.tftpl"
#cloud-config
package_update: true
packages:
  - nginx
write_files:
  - path: /var/www/html/index.html
    content: |
      <h1>${title}</h1>
      <p>Сервер развёрнут из конфигурации Terraform (ЛР 4).</p>
runcmd:
  - systemctl enable --now nginx
```

### 3.2. Новые переменные

Добавьте в `variables.tf`:

```hcl title="variables.tf (добавить)"
variable "vm_size" {
  description = "Размер VM"
  type        = string
  default     = "Standard_B2s"
}

variable "admin_username" {
  type    = string
  default = "azureuser"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}
```

### 3.3. VM и реестр

Добавьте в `main.tf`:

```hcl title="main.tf (добавить)"
resource "azurerm_public_ip" "vm" {
  name                = "${local.name}-pip"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_network_interface" "vm" {
  name                = "${local.name}-nic"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  tags                = var.tags

  ip_configuration {
    name                          = "ipconfig"
    subnet_id                     = azurerm_subnet.this.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm.id
  }
}

resource "azurerm_linux_virtual_machine" "vm" {
  name                  = "${local.name}-vm"
  computer_name         = "web"
  resource_group_name   = data.azurerm_resource_group.lab.name
  location              = local.location
  size                  = var.vm_size
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.vm.id]
  custom_data = base64encode(templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
    title = "Создано Terraform: ${local.name}"
  }))
  tags = var.tags

  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}

resource "azurerm_container_registry" "acr" {
  name                = "acr${var.prefix}${random_string.suffix.result}"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = var.tags
}
```

И выходные значения в `outputs.tf`:

```hcl title="outputs.tf (добавить)"
output "vm_public_ip" {
  description = "Внешний IP-адрес VM"
  value       = azurerm_public_ip.vm.ip_address
}

output "ssh_command" {
  value = "ssh ${var.admin_username}@${azurerm_public_ip.vm.ip_address}"
}

output "web_url" {
  value = "http://${azurerm_public_ip.vm.ip_address}"
}

output "acr_login_server" {
  value = azurerm_container_registry.acr.login_server
}
```

### 3.4. Развёртывание

```bash
terraform plan -out=tfplan      # 4 to add, 0 to change
terraform apply tfplan          # 2–3 минуты
terraform output
```

Terraform сам определил порядок создания по ссылкам между ресурсами: IP и сетевой интерфейс до VM. Посмотрите граф зависимостей:

```bash
terraform graph | grep -E '"azurerm_(linux|network_interface|public_ip)' | head
```

Через 1–2 минуты после создания cloud-init установит nginx:

```bash
curl -s $(terraform output -raw web_url)
$(terraform output -raw ssh_command) hostname
```

Отправьте образ из ЛР 1 в созданный Terraform реестр:

```bash
ACR=$(terraform output -raw acr_login_server)
az acr login -n ${ACR%%.*}
docker tag hello:1.0 $ACR/hello:1.0 && docker push $ACR/hello:1.0
az acr repository list -n ${ACR%%.*} -o table
```

!!! success "Проверка задания 3"
    `curl` по `web_url` возвращает страницу «Создано Terraform», вход по SSH работает, образ `hello` виден в реестре.

---

## Задание 4. Модуль и перенос ресурсов

Сеть — типовой блок, который пригодится в других проектах. Вынесем её в локальный модуль `modules/network`.

### 4.1. Модуль

```bash
mkdir -p modules/network
```

```hcl title="modules/network/variables.tf"
variable "name" {
  type = string
}
variable "resource_group_name" {
  type = string
}
variable "location" {
  type = string
}
variable "address_space" {
  type = string
}
variable "allowed_cidr" {
  type = string
}
variable "allowed_ports" {
  type    = list(number)
  default = [22]
}
variable "tags" {
  type    = map(string)
  default = {}
}
```

Перенесите четыре сетевых ресурса из `main.tf` в `modules/network/main.tf`, заменив `local.*` и `data.*` на переменные модуля:

??? note "modules/network/main.tf"
    ```hcl
    resource "azurerm_virtual_network" "this" {
      name                = "${var.name}-vnet"
      resource_group_name = var.resource_group_name
      location            = var.location
      address_space       = [var.address_space]
      tags                = var.tags
    }

    resource "azurerm_subnet" "this" {
      name                 = "default"
      resource_group_name  = var.resource_group_name
      virtual_network_name = azurerm_virtual_network.this.name
      address_prefixes     = [cidrsubnet(var.address_space, 8, 1)]
    }

    resource "azurerm_network_security_group" "this" {
      name                = "${var.name}-nsg"
      resource_group_name = var.resource_group_name
      location            = var.location
      tags                = var.tags

      dynamic "security_rule" {
        for_each = { for i, port in var.allowed_ports : port => i }
        content {
          name                       = "allow-${security_rule.key}"
          priority                   = 100 + security_rule.value * 10
          direction                  = "Inbound"
          access                     = "Allow"
          protocol                   = "Tcp"
          source_port_range          = "*"
          destination_port_range     = tostring(security_rule.key)
          source_address_prefix      = var.allowed_cidr
          destination_address_prefix = "*"
        }
      }
    }

    resource "azurerm_subnet_network_security_group_association" "this" {
      subnet_id                 = azurerm_subnet.this.id
      network_security_group_id = azurerm_network_security_group.this.id
    }
    ```

```hcl title="modules/network/outputs.tf"
output "vnet_id" {
  value = azurerm_virtual_network.this.id
}
output "subnet_id" {
  value = azurerm_subnet.this.id
}
output "nsg_name" {
  value = azurerm_network_security_group.this.name
}
```

### 4.2. Вызов модуля

В корневом `main.tf` вместо удалённых ресурсов добавьте вызов модуля и исправьте ссылку на подсеть в сетевом интерфейсе:

```hcl title="main.tf (фрагмент)"
module "network" {
  source              = "./modules/network"
  name                = local.name
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = local.location
  address_space       = var.address_space
  allowed_cidr        = var.allowed_cidr
  allowed_ports       = [22, 80]
  tags                = var.tags
}

# в azurerm_network_interface.vm:
#     subnet_id = module.network.subnet_id
```

В `outputs.tf` удалите `vnet_name` и `subnet_prefix` (они ссылались на удалённые ресурсы).

```bash
terraform init            # подключает модуль
terraform plan
```

План предлагает **удалить** сеть и создать её заново: для Terraform `azurerm_subnet.this` и `module.network.azurerm_subnet.this` — разные объекты. Удаление сети сломает VM. Не применяйте этот план!

### 4.3. Блоки moved

```hcl title="moved.tf"
# Ресурсы сети перенесены из корневого модуля в modules/network.
# Блоки moved говорят Terraform, что это те же объекты: он переименует их в состоянии, а не пересоздаст.
moved {
  from = azurerm_virtual_network.this
  to   = module.network.azurerm_virtual_network.this
}

moved {
  from = azurerm_subnet.this
  to   = module.network.azurerm_subnet.this
}

moved {
  from = azurerm_network_security_group.this
  to   = module.network.azurerm_network_security_group.this
}

moved {
  from = azurerm_subnet_network_security_group_association.this
  to   = module.network.azurerm_subnet_network_security_group_association.this
}
```

```bash
terraform plan            # "has moved to", 0 to add, 0 to destroy
terraform apply
terraform state list
```

!!! success "Проверка задания 4"
    План показывает четыре строки *has moved to* и *0 to destroy*; после `apply` ресурсы сети в состоянии имеют адреса `module.network.*`, VM продолжает отвечать.

---

## Задание 5. Удалённое состояние в Azure Storage

Локальный `terraform.tfstate` нельзя разделить с коллегами и легко потерять. Перенесём состояние в контейнер Azure Storage: там оно хранится централизованно и блокируется на время `apply`.

### 5.1. Хранилище

Хранилище состояния создают отдельно от конфигурации, которая в нём хранится (здесь — через Azure CLI):

```bash
SA=tfstate$(echo $RANDOM$RANDOM | cut -c1-8)
az storage account create -g $LAB_RESOURCE_GROUP -n $SA --sku Standard_LRS \
  --min-tls-version TLS1_2 --allow-blob-public-access false -o table
KEY=$(az storage account keys list -g $LAB_RESOURCE_GROUP -n $SA --query [0].value -o tsv)
az storage container create -n tfstate --account-name $SA --account-key "$KEY" -o table
echo "Учётная запись: $SA"
```

### 5.2. Backend

```hcl title="backend.tf"
terraform {
  backend "azurerm" {
    resource_group_name  = "<LAB_RESOURCE_GROUP>"
    storage_account_name = "<имя учётной записи>"
    container_name       = "tfstate"
    key                  = "lab4.terraform.tfstate"
    use_msi              = true
  }
}
```

Подставьте значения (в блоке `backend` нельзя использовать переменные):

```bash
sed -i -e "s/<LAB_RESOURCE_GROUP>/$LAB_RESOURCE_GROUP/" -e "s/<имя учётной записи>/$SA/" backend.tf
terraform init -migrate-state      # ответьте yes: скопировать состояние в Azure
```

```bash
az storage blob list -c tfstate --account-name $SA --account-key "$KEY" --query "[].name" -o tsv
rm terraform.tfstate terraform.tfstate.backup
terraform plan                     # No changes: состояние читается из Azure
```

!!! success "Проверка задания 5"
    В контейнере `tfstate` есть blob `lab4.terraform.tfstate`, локальных файлов состояния нет, `terraform plan` сообщает *No changes*.

---

## Задание 6. Дрейф и удаление

### 6.1. Ручное изменение

Представим, что коллега поменял ресурс в портале в обход Terraform:

```bash
VNET=$(az network vnet list -g $LAB_RESOURCE_GROUP --query "[?starts_with(name,'lab4-')].name" -o tsv)
az network vnet update -g $LAB_RESOURCE_GROUP -n $VNET --set tags.owner=manual -o none
terraform plan
```

План показывает **дрейф**: тег `owner` будет удалён, чтобы вернуть описанное в коде состояние.

```bash
terraform apply           # конфигурация снова источник истины
terraform plan            # No changes
```

!!! tip "Что делать с дрейфом"
    Либо вернуть ресурс к коду (`apply`), либо, если изменение правильное, внести его в код. Регулярный `terraform plan` в CI (например, по расписанию) — простой способ замечать дрейф.

### 6.2. Удаление

```bash
terraform plan -destroy
terraform destroy         # ответьте yes, 3–5 минут
az storage account delete -g $LAB_RESOURCE_GROUP -n $SA --yes
az resource list -g $LAB_RESOURCE_GROUP -o table          # пусто
```

!!! success "Проверка задания 6"
    Дрейф обнаружен и устранён, после `destroy` в группе ресурсов не осталось ресурсов ЛР 4.

### Контрольный список

- [ ] Объясняю, что делают `init`, `plan`, `apply`, `destroy` и зачем `.terraform.lock.hcl`
- [ ] Различаю `resource`, `data`, `variable`, `locals`, `output`
- [ ] Использую `validation`, `tfvars` и `TF_VAR_*`
- [ ] Понимаю, как Terraform строит порядок создания по ссылкам
- [ ] Выношу ресурсы в модуль и переношу их без пересоздания через `moved`
- [ ] Храню состояние в Azure Storage
- [ ] Обнаруживаю и устраняю дрейф

## Дополнительные задания

1. **Bicep → Terraform.** Посмотрите Bicep-шаблон демо [AZD-ACI-Demo](https://github.com/maartenvandiemen/AZD-ACI-Demo) из галереи Trainer Demo Deploy и опишите то же на Terraform: `azurerm_container_group`, который запускает образ `hello:1.0` из вашего ACR (для доступа к ACR используйте `identity` и роль `AcrPull`, назначенную через `azurerm_role_assignment`).
2. **count и for_each.** Создайте две VM (`web1`, `web2`) с помощью `for_each` по набору имён и выведите словарь «имя → IP».
3. **Импорт.** Создайте ресурс вручную (`az network public-ip create ...`) и подключите его к Terraform блоком `import` без пересоздания.
4. **Переменные окружения.** Сделайте `terraform.tfvars` необязательным: задайте `allowed_cidr` через `TF_VAR_allowed_cidr`.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `AuthorizationFailed ... does not have authorization to perform action 'Microsoft.Resources/subscriptions/resourcegroups/write'` | Попытка создать группу ресурсов: используйте `data "azurerm_resource_group"` |
| `Error: ... registering resource provider` | Не задано `resource_provider_registrations = "none"` в провайдере |
| `building account: ... could not acquire access token ... MSI` | Нет `ARM_USE_MSI=true` / `ARM_SUBSCRIPTION_ID`: `source /etc/profile.d/devops-lab-env.sh` |
| `Error acquiring the state lock` | Предыдущий `apply` прерван: дождитесь его или `terraform force-unlock <ID>` |
| `curl` к VM не отвечает | cloud-init ещё ставит nginx (1–2 мин) или IP workstation изменился: проверьте `allowed_cidr` |
| `SkuNotAvailable` для VM | Размер недоступен в регионе: `-var vm_size=Standard_B2ms` или другой размер из `az vm list-skus -l <регион> -o table` |
| `The registry name ... is already in use` | Имя ACR глобальное: измените `prefix`, суффикс сгенерируется заново |
| `Inconsistent dependency lock file` | Изменились требования к провайдерам: `terraform init -upgrade` |
