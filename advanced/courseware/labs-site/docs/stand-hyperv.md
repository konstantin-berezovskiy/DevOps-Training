# Локальный стенд Hyper-V

Все пять работ курса и итоговую работу можно выполнить на VM сервера 214 или 223, без Azure. Используйте описания с пометкой **(Hyper-V)**: в них адреса и настройки локального стенда.

## Состав стенда

| Машина | VM в Hyper-V | Назначение | Адрес | Ресурсы |
|---|---|---|---|---|
| `workstation` | `devops-workstation` | Рабочее место: Git, Docker, Minikube, kubectl, Helm 4, Kustomize, istioctl, Ansible, OpenTofu. В контейнерах — GitLab (ЛР 3), Prometheus/Grafana и ELK (ЛР 4) | 192.168.56.10 | 4 vCPU, 12 ГБ |
| `node1` | `devops-node1` | Удалённый Git-репозиторий (ЛР 1), веб-сервер и балансировщик (ЛР 2), staging (ЛР 3), control plane Kubernetes (ЛР 5) | 192.168.56.11 | 1 vCPU, 2 ГБ |
| `node2` | `devops-node2` | Веб-сервер (ЛР 2), production (ЛР 3), рабочий узел Kubernetes (ЛР 5) | 192.168.56.12 | 1 vCPU, 2 ГБ |

Сеть 192.168.56.0/24 внутренняя: VM доступны только с самого сервера. Для ЛР 5 узлам нужен второй vCPU, как его добавить — в задании 1.0 работы. Для итоговой работы — то же (этап 0).

## Подключение

=== "VS Code (рекомендуется)"

    1. На рабочем столе сервера откройте ярлык **DevOps углублённый — локальный стенд (Hyper-V)**.
    2. Терминал: **Терминал → Создать терминал**. Он работает на `workstation`, в папке `~/advanced`.
    3. Описания работ — папка **Описания ЛР (углублённый)**, файлы `labs/labN-hyperv.md`.

=== "Терминал (SSH)"

    ```powershell
    ssh local-ws
    ```

## Веб-интерфейсы

Откройте в браузере **на сервере** (в сеансе RDP), с других компьютеров эти адреса недоступны:

| Адрес | Сервис | Работа | Вход |
|---|---|---|---|
| `http://192.168.56.10:8929` | GitLab | ЛР 3 | `root` / пароль из `~/.gitlab-root-password` |
| `http://192.168.56.10:9090` | Prometheus | ЛР 4 | — |
| `http://192.168.56.10:9093` | Alertmanager | ЛР 4 | — |
| `http://192.168.56.10:3000` | Grafana | ЛР 4 | `admin` / `devops` |
| `http://192.168.56.10:5601` | Kibana | ЛР 4 | — |
| `http://192.168.56.10:8000` | «Каталог» на рабочей VM | ЛР 4 | — |
| `http://192.168.56.10:8000`, `:8001`, `:8002` | «Магазин» (production, staging) и итоговый тест | Итоговая работа | `/admin`: `teacher` / ваш пароль |
| `http://192.168.56.10:18080` | Istio ingress (через `kubectl port-forward --address 0.0.0.0`) | ЛР 5 | — |

## Память рабочей VM

У `workstation` 12 ГБ ОЗУ, меньше, чем у стенда в Azure. Держите запущенным только то, что нужно текущей работе:

| Компонент | Память | Остановить / запустить |
|---|---|---|
| GitLab + Runner | 4-5 ГБ | `cd ~/advanced/lab3/gitlab && docker compose stop` / `start` |
| Prometheus, Grafana и др. | ≈ 1 ГБ | `cd ~/advanced/lab4/monitoring && docker compose stop` / `start` |
| ELK | ≈ 3,5 ГБ | `cd ~/advanced/lab4/elk && docker compose stop` / `start` |
| Minikube `adv` (с Istio) | до 7 ГБ | `minikube stop -p adv` / `minikube start -p adv` |

GitLab и Minikube `adv` одновременно не помещаются.

## Проверка стенда

```bash
cat /var/lib/devops-advanced-ready       # READY <дата>
git --version; docker version --format '{{.Server.Version}}'
helm version --short; kustomize version; istioctl version --remote=false
tofu version | head -1; ansible --version | head -1
ansible all -i ~/labs/lab3/inventory.ini -m ping
ssh node1 docker --version; ssh node2 docker --version
```

!!! success "Проверка"
    Все команды выполнились без ошибок, узлы отвечают `pong`.

!!! tip "VM не отвечает"
    На сервере в PowerShell от имени администратора: `Get-VM devops-*`, при необходимости `Start-VM devops-workstation, devops-node1, devops-node2`.
