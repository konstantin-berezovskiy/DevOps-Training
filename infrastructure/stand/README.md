# Лабораторный стенд курса «DevOps для инженеров. Базовый уровень»

Два варианта с одинаковым набором инструментов (общие скрипты в `scripts/`):

| | Azure (основной) | Локально (запасной) |
|---|---|---|
| Где | Подписка преподавателя/учебного центра | Сервер Windows Server 2019 с Hyper-V в учебном центре (Vagrant); подходит и ПК с VirtualBox |
| Рабочая VM | Ubuntu 24.04, Standard_D4s_v5 (4 vCPU / 16 ГБ), диск 64 ГБ | Ubuntu 24.04, 4 vCPU / 12 ГБ |
| Узлы для Ansible | 2 × Standard_B2s, только внутренний IP | 2 × 1 vCPU / 1 ГБ |
| Terraform (ЛР 4, итоговая) | Реальный Azure: песочница `<prefix>-<login>-lab-rg`, вход через managed identity рабочей VM | Провайдеры `docker`/`local`; облачная часть показывается демонстрацией |

Состав рабочей VM: Docker Engine + Compose, Minikube, kubectl, Helm, Ansible, Terraform, Azure CLI, git, Python 3; предзагружены образы `nginx:alpine`, `python:3.12-slim`, `mcr.microsoft.com/dotnet/sdk:11.0`, `aspnet:11.0`. Ansible-инвентарь `~/labs/lab3/inventory.ini` и SSH-ключ для узлов создаются автоматически.

## Вариант 1. Azure

Основной способ развёртывания — скрипты Azure CLI (`azcli/`), Terraform на ПК преподавателя не нужен. Требования: PowerShell 5.1 или 7+, Azure CLI, OpenSSH Client, роль **Owner** (или Contributor + User Access Administrator) в подписке — стенд назначает рабочим VM роль Contributor на их песочницу.

Квоты: на слушателя 8 vCPU (4 D-серии + 4 B-серии) плюс запас для итоговой ЛР. На 12 слушателей нужно ≈ 50 vCPU семейства DSv5 и ≈ 50 vCPU семейства B в регионе — проверьте заранее: `az vm list-usage -l westeurope -o table`.

```powershell
az login
cd azcli
.\deploy-stand.ps1 -SubscriptionId <id> -Students t01,t02,t03 -AllowedSourceCidr <IP класса>/32
# Карточки доступа (логин/пароль/IP) для раздачи:
Import-Csv .\out\access.csv | Format-Table
.\start-stop.ps1 -Action start      # утром; stop — вечером (кроме автоотключения)
.\remove-stand.ps1                  # после курса; -Students t01 — одного слушателя
```

При массовом создании VM Azure иногда отвечает `RequestsLimitReached`: скрипт сам удаляет недосозданную VM и повторяет попытку (до 3 раз). Пароли в сообщения об ошибках не выводятся. Поиск групп стенда: `az group list --query "[?tags.course && starts_with(tags.course,'devops-basic')].name" -o tsv` (проверка `tags.course &&` нужна, иначе запрос падает на группах без тегов).

### Bicep и Terraform (повторная установка)

Конфигурация стендов s01, s02 и t01, снятая с Azure 26.12.2026, описана дважды: `bicep/` и `azure/` (Terraform). Обе версии читают один файл настроек и общие `cloud-init/` и `scripts/`, поэтому создают одинаковые стенды. Для каждого стенда:

- группы `devops-<логин>-stand-rg` и `devops-<логин>-lab-rg` (песочница, роль Contributor у рабочей VM);
- VNet 10.10.0.0/16 с приватной подсетью, NAT Gateway, NSG;
- рабочая VM D4s_v5 (Premium SSD 64 ГБ, публичный IP) и узлы node1/node2 B2s (10.10.1.11, .12);
- автоотключение в 14:30 UTC (17:30 МСК);
- ПО базового и углублённого курсов (`"advanced": false` — только базовый).

Настройки (файл не попадает в Git):

```powershell
Copy-Item stands.example.tfvars.json stands.tfvars.json   # регионы стендов сохранены, IP-адреса замените своими
```

Bicep (нужны Azure CLI и OpenSSH Client; компилятор Bicep `az` скачает сам):

```powershell
.\bicep\deploy.ps1 -SubscriptionId <id> -WhatIf      # показать изменения
.\bicep\deploy.ps1 -SubscriptionId <id>              # создать; карточки — bicep\out\access.csv
```

Terraform (нужен доступ к registry.terraform.io; версии провайдеров закреплены в `.terraform.lock.hcl`):

```powershell
cd azure
terraform init
terraform apply -var subscription_id=<id> -var-file="../stands.tfvars.json"   # карточки — azure/out/access.csv
```

Состояние Terraform содержит пароли и закрытые ключи: в Git его не добавляйте. Не применяйте Bicep и Terraform к одному и тому же стенду.

После установки (20–30 минут: `cat /var/lib/devops-course-ready /var/lib/devops-advanced-ready`):

1. Обновите адреса `devops-<логин>` в `~/.ssh/config`: публичные IP будут новыми.
2. Скопируйте материалы: `workplace\sync-demo.ps1 -SshHost devops-s01 -Clean`, затем то же с `-Course advanced`.
3. На серверах слушателей запустите `workplace\setup-workplace.ps1` с новыми адресами.

Квота: стенду нужно 8 vCPU, в регионе доступно 20, поэтому в одном регионе помещаются два стенда.

Чего в коде нет: работ слушателей, данных GitLab и Grafana, кластеров Kubernetes и пакетов, которые ставились по ходу лабораторных (nginx, kubeadm, node_exporter и т. п.). На s01 слушатель сам поставил `net-tools`, `ansible-lint` и OpenTofu.

Отличия от удалённых стендов: порты 8001–8003 открыты и на s01, s02 (раньше только на t01), DNS-имена получат другой суффикс, на рабочие VM добавляются все ключи из `azcli/keys`.

**Проверено 26.12.2026:** `az bicep build` без предупреждений; `what-if` для трёх работающих стендов (существенных отличий, кроме перечисленных, нет) и для нового; `terraform validate` и `plan` (70 ресурсов); шаблоны cloud-init — `cloud-init schema`. **Не проверено:** создание стенда с нуля этим кодом (`create`/`apply`) и установка углублённого курса из cloud-init. Проверенный на практике путь — `azcli/deploy-stand.ps1` и `azcli/upgrade-advanced.ps1`.

Готовность VM: установка идёт 6–12 минут после создания VM. Проверка: `ssh student@<ip> cat /var/lib/devops-course-ready` (должно вернуть `READY`), лог — `/var/log/devops-course-install.log`.

Автоотключение в 14:30 UTC, это 17:30 МСК (в `deploy-stand.ps1` — `-ShutdownUtc`, в Bicep и Terraform — `shutdown_time`). Утром включить все VM:

```bash
az vm start --ids $(az vm list --query "[?tags.course=='devops-basic'].id" -o tsv)
```

После курса: `azcli/remove-stand.ps1` или `terraform destroy` (удаляют и ресурсы, созданные слушателями в песочницах).

Ориентировочная стоимость (West Europe, pay-as-you-go): D4s_v5 ≈ 0,19 USD/ч, B2s ≈ 0,05 USD/ч → ≈ 0,30 USD/ч на слушателя, ≈ 12–15 USD на слушателя за 5 дней по 8 ч с ночным отключением.

## Вариант 2. Серверы учебного центра (Vagrant + Hyper-V)

На сервере Windows Server 2019 заранее: роль Hyper-V, внутренний коммутатор с NAT и DHCP (см. `../../instructor/requirements.md`, раздел 2.5). Запуск: `$env:WS_MEMORY=12288; $env:NODE_MEMORY=2048; vagrant up --provider=hyperv` (при запросе коммутатора выбрать `LabNAT`).

Требования к ПК: см. `../../instructor/requirements.md`. Установить VirtualBox 7.1+ (или включить Hyper-V) и Vagrant 2.4+.

```powershell
cd local
vagrant up                        # VirtualBox
vagrant up --provider=hyperv      # Hyper-V, PowerShell от имени администратора
vagrant ssh workstation
```

Для ПК с 8–12 ГБ ОЗУ: `$env:NODE_COUNT=1; $env:WS_MEMORY=6144; vagrant up`.

Hyper-V: на Windows Server нет Default Switch, поэтому сначала запустите `local/setup-hyperv-host.ps1` (коммутатор LabNAT + NAT + DHCP с резервированием IP по MAC). В Vagrantfile MAC-адреса машин фиксированы, поэтому IP совпадают с Ansible-инвентарём (192.168.56.10–.12). Вложенная виртуализация для Minikube внутри Ubuntu не нужна: используется драйвер `docker`.

### Повторная установка локальных стендов (серверы 214 и 223)

1. На сервере, PowerShell от администратора: `hyperv\deploy-hyperv-stand.ps1` — сеть LabNAT, `workstation` и узлы. Пароль и ключи создаются на сервере (`C:\DevOpsStand\access.txt`, `keys`), в репозитории их нет.
2. На сервере от имени слушателя: `workplace\setup-workplace.ps1`, затем `workplace\add-local-practice.ps1` — VS Code, SSH и рабочая область.
3. С ПК преподавателя: `hyperv\sync-local.ps1 -Server <сервер> -Credential (Get-Credential) -Tools` — материалы и инструменты углублённого курса.

`deploy-hyperv-stand.ps1` собран из `deploy-hyperv-stand.template.ps1` и `install-workstation-noterraform.sh`. Удалить VM: ключ `-Remove`.

### Углублённый курс на локальных VM

Все пять работ выполняются на VM Hyper-V без Azure; описания с пометкой «(Hyper-V)» — `advanced/courseware/labs-site/docs/labs/labN-hyperv.md`.

- `hyperv/sync-local.ps1 -Server <сервер> -Credential (Get-Credential)` копирует материалы в `~/course/advanced` рабочей VM, заменяет в файлах ЛР 3–5 адреса `10.10.1.x` на `192.168.56.x` и ставит OpenTofu с локальным зеркалом провайдеров (ЛР 2).
- Ключ `-Tools` (один раз на стенд, 10–15 минут) дополнительно ставит инструменты и образы ЛР 3–5 и Docker на `node1`/`node2`. Работающие контейнеры рабочей VM не останавливаются.
- `workplace/add-local-practice.ps1` на сервере слушателя создаёт рабочую область VS Code и ярлык.
- Описания ЛР 1, 3, 4 и 5 для Hyper-V создаёт `make-hyperv-docs.py` из описаний для Azure: правьте `labN.md` и запускайте скрипт. ЛР 2 ведётся отдельно.

## Что проверено

Пробный прогон в Azure 14.12.2026 (West Europe, 1 слушатель, `azcli/deploy-stand.ps1` с ПК преподавателя):

- Развёртывание ≈ 6 мин; первая попытка упала на `RequestsLimitReached` (после этого в скрипт добавлен автоповтор).
- cloud-init ≈ 5,5 мин, `READY`. Версии: Docker 29.10, Compose v5.8, kubectl v1.37, Minikube v1.39, ansible-core 2.21, Terraform 1.17, az 2.94, Helm 3.22.
- ЛР 1 пройдена целиком: hello-world, Ansible ping узлов, `minikube start` (≈ 2 мин, в основном загрузка kicbase 0,5 ГБ), Flask-образ и `/health`, Redis в общей сети, eShop `docker compose up --build` ≈ 6,5 мин (:5106 и :5200/swagger → 200), managed identity видит песочницу.
- Загрузка образов .NET с MCR в West Europe была нестабильной: предзагрузка теперь повторяется 3 раза, а сборка всё равно докачивает их сама.
- Удаление `remove-stand.ps1` ≈ 7 мин, ресурсов не осталось.

Статически: `terraform validate`/`fmt` (azurerm 5.16), `ruby -c Vagrantfile`, `bash -n` для скриптов. **Не проверены:** `vagrant up` и `setup-hyperv-host.ps1` (нет Windows Server в среде проверки).
