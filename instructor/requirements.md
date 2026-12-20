# Курс «DevOps для инженеров. Базовый уровень» (40 ак. ч.)
# Требования к ПК слушателей и к лабораторному стенду

## 1. Требования к ПК слушателя

### 1.1. Основной вариант (стенд в Azure)

Лабораторные выполняются на удалённой виртуальной машине; ПК служит терминалом.

| Параметр | Минимум | Рекомендуется |
|---|---|---|
| ОС | Windows 10 22H2 / Windows 11, macOS 13+, Linux с графической оболочкой | Windows 11 |
| Процессор | 2 ядра | 4 ядра |
| ОЗУ | 8 ГБ | 16 ГБ |
| Монитор | 1 × Full HD | 2 монитора или 1 × 27" (инструкция + терминал) |
| ПО | Современный браузер (Edge, Chrome, Firefox); клиент SSH (OpenSSH в Windows 10/11 встроен) | Visual Studio Code + расширения Remote - SSH, YAML, HashiCorp Terraform, Ansible, Docker, Kubernetes |
| Права | Установка расширений VS Code (без прав администратора) | — |

Сеть:
- Доступ в Интернет не менее 10 Мбит/с на слушателя.
- Исходящие соединения: TCP 22 (SSH) к IP-адресам стенда в Azure; TCP 443 к `*.azure.com`, `*.microsoft.com`, `github.com`, `*.github.io`.
- Если исходящий 22 порт закрыт корпоративным файрволом — сообщить заранее (возможен доступ через Azure Bastion, требует отдельной настройки).
- Публичный IP (или диапазон) учебного класса — передать преподавателю не позднее чем за 3 рабочих дня: по нему открывается доступ к стенду.

### 1.2. Запасной вариант (серверы Windows Server 2019 в учебном центре)

Каждому слушателю выделяется сервер (физический или VM) Windows Server 2019 с Hyper-V в учебном центре; стенд курса разворачивается внутри него (раздел 2.5). ПК слушателя, как и в основном варианте, служит только терминалом.

| Параметр | Требование |
|---|---|
| ОС | Windows 10/11 (или класс с тонкими клиентами) |
| ОЗУ | 8 ГБ |
| ПО | Клиент удалённого рабочего стола (mstsc), браузер; VS Code + Remote - SSH — по желанию |
| Сеть | Доступ к серверу слушателя по RDP (TCP 3389) в сети учебного центра |

## 2. Требования к лабораторному стенду

### 2.1. Состав стенда на одного слушателя

| Машина | Назначение | Azure | Сервер Windows Server 2019 (Hyper-V) |
|---|---|---|---|
| `workstation` | Рабочее место: Docker, Minikube, kubectl, Helm, Ansible, Terraform, Azure CLI, git | Ubuntu 24.04, Standard_D4s_v5 (4 vCPU, 16 ГБ), Premium SSD 64 ГБ, публичный IP | Ubuntu 24.04, 4 vCPU, 12 ГБ, 64 ГБ |
| `node1`, `node2` | Управляемые узлы для ЛР 3 (Ansible) | Ubuntu 24.04, Standard_B2s (2 vCPU, 4 ГБ), только внутренний IP | Ubuntu 24.04, 1 vCPU, 2 ГБ |
| Песочница Azure | Ресурсы, которые слушатель создаёт Terraform-ом (ЛР 4, итоговая ЛР) | Группа ресурсов `<prefix>-<логин>-lab-rg`, роль Contributor для managed identity рабочей VM | — (провайдеры `docker`, `local`) |

### 2.2. Программное обеспечение рабочей VM

Устанавливается автоматически скриптом `stand/scripts/install-workstation.sh` (актуальные стабильные версии на дату развёртывания):

- Docker Engine, Docker Compose (plugin), Buildx
- Minikube (драйвер `docker`), kubectl, Helm 3
- Ansible (ansible-core + коллекции из PPA)
- Terraform, Azure CLI
- git, Python 3, jq, vim/nano
- Предзагруженные образы: `nginx:alpine`, `python:3.12-slim`, `mcr.microsoft.com/dotnet/sdk:11.0`, `mcr.microsoft.com/dotnet/aspnet:11.0`

### 2.3. Сетевой доступ со стенда

Рабочая VM должна иметь исходящий доступ в Интернет (HTTPS) к:
`download.docker.com`, `registry-1.docker.io`, `mcr.microsoft.com`, `api.nuget.org`, `cdnjs.cloudflare.com`/`api.cdnjs.com` (сборка eShopOnWeb), `github.com`, `dl.k8s.io`, `pkgs.k8s.io`, `storage.googleapis.com` (Minikube), `registry.k8s.io`, `apt.releases.hashicorp.com`, `registry.terraform.io`, `releases.hashicorp.com`, `packages.microsoft.com`, `management.azure.com`, `login.microsoftonline.com`, `ppa.launchpadcontent.net`, `galaxy.ansible.com`, `pypi.org`.

### 2.4. Требования к подписке Azure (основной вариант)

- Подписка с возможностью создавать VM (не Azure for Students / Free с жёсткими лимитами).
- Права преподавателя: Owner (или Contributor + User Access Administrator) на подписку.
- Квоты в выбранном регионе на N слушателей: семейство DSv5 ≥ 4 × N vCPU, семейство B ≥ 4 × N vCPU (+ 4 × N vCPU B-серии для итоговой ЛР), Public IP Standard ≥ 2 × N.
- Зарегистрированные провайдеры ресурсов: Microsoft.Compute, Microsoft.Network, Microsoft.Storage, Microsoft.ContainerRegistry, Microsoft.ContainerInstance, Microsoft.DevTestLab.
- Бюджет: ≈ 0,30 USD/ч на слушателя при работе (≈ 12–15 USD на слушателя за курс при ночном отключении), плюс ресурсы итоговой ЛР.

### 2.5. Запасной стенд: серверы Windows Server 2019 с Hyper-V в учебном центре

Каждому слушателю выделяется сервер Windows Server 2019 с ролью Hyper-V (физический или VM), внутри которого Vagrant (или преподаватель заранее) поднимает Linux-машины стенда. Все инструменты курса работают внутри Ubuntu; сам Windows Server служит только гипервизором и терминалом.

**Ресурсы сервера слушателя**

| Параметр | Минимум | Рекомендуется | Расход стенда |
|---|---|---|---|
| vCPU | 6 | 8 | workstation 4 + node1/node2 по 1 (+2 на итоговую ЛР) |
| ОЗУ | 24 ГБ | 32 ГБ | workstation 12 ГБ + узлы 2 × 2 ГБ (+2 × 2 ГБ на итоговую ЛР) + Windows ≈ 4 ГБ ≈ 24 ГБ |
| Диск | 200 ГБ SSD | 256 ГБ+ SSD | ≈ 80–100 ГБ (VHDX + образы контейнеров + box Vagrant) |

**Если сервер слушателя сам является VM — условия на хосте виртуализации** (для физического сервера: включить Intel VT-x/AMD-V в BIOS/UEFI)

- Включена вложенная виртуализация:
  - хост Hyper-V: `Set-VMProcessor -VMName <vm> -ExposeVirtualizationExtensions $true` (VM выключена), статическая память (без Dynamic Memory);
  - хост Hyper-V: `Set-VMNetworkAdapter -VMName <vm> -MacAddressSpoofing On` (иначе вложенные VM не выйдут в сеть через внешний коммутатор);
  - VMware vSphere/Workstation: «Expose hardware assisted virtualization to the guest OS»;
  - Azure: размеры с поддержкой nested virtualization (Dv5/Dsv5, Ev5/Esv5 и др., не B-серия), Security type = Standard (Trusted Launch с VBS ломает Hyper-V внутри).

**Сеть на сервере слушателя**

- В Windows Server 2019 нет коммутатора «Default Switch» (он есть только в Windows 10/11). Нужно:
  - внутренний коммутатор + NAT: `New-VMSwitch -Name LabNAT -SwitchType Internal`, `New-NetIPAddress -IPAddress 192.168.56.1 -PrefixLength 24 -InterfaceAlias "vEthernet (LabNAT)"`, `New-NetNat -Name LabNAT -InternalIPInterfaceAddressPrefix 192.168.56.0/24`;
  - роль DHCP Server на этом же Windows Server с резервированием IP для машин стенда (всё делает скрипт `stand/local/setup-hyperv-host.ps1`, шлюз 192.168.56.1, DNS — DNS-сервер учебного центра или публичный) **или** статические IP в Ubuntu через netplan — Vagrant с провайдером Hyper-V сам IP не назначает.
- Исходящий Интернет с хоста (список адресов — раздел 2.3).

**Программное обеспечение на сервере слушателя (ставится заранее)**

- Роль Hyper-V + средства управления, роль DHCP Server (если без статических IP).
- Vagrant 2.4+, Git for Windows, OpenSSH Client, VS Code с Remote-SSH, PowerShell 7 (рекомендуется).
- Заранее скачанный box `bento/ubuntu-24.04` (provider hyperv) или готовый «золотой» VHDX стенда — экономит 20–30 минут и трафик в первый день.

**Что не работает на Windows Server 2019 и почему это не мешает курсу**

- Docker Desktop и WSL 2 на Windows Server 2019 не поддерживаются → Docker, Minikube, Ansible, Terraform запускаются в Ubuntu `workstation`.
- Minikube работает с драйвером `docker` внутри `workstation`, третий уровень вложенной виртуализации не нужен.
- Terraform в ЛР 4 без подписки Azure: провайдеры `kreuzwerker/docker` и `local`; опционально `taliesins/hyperv` (создание VM Hyper-V на этом же Windows Server через WinRM) — ближе всего к «облачной» практике. При наличии подписки Azure ЛР 4 выполняется в Azure как в основном варианте.

## 3. Проверка готовности (выполняет слушатель в первый день)

```bash
cat /var/lib/devops-course-ready          # READY
docker run --rm hello-world
minikube start --driver=docker && kubectl get nodes
ansible -i ~/labs/lab3/inventory.ini all -m ping
terraform version && az version
```
