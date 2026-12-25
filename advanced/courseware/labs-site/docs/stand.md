# Стенд и подключение

## Состав стенда

| Машина | Назначение | Адрес |
|---|---|---|
| `workstation` | Рабочее место: Git, Docker, Minikube, kubectl, Helm 4, Kustomize, istioctl, Ansible, Terraform, Azure CLI. В контейнерах — GitLab (ЛР 3), Prometheus/Grafana и ELK (ЛР 4) | выдаёт преподаватель |
| `node1` | Удалённый Git-репозиторий (ЛР 1), веб-сервер и балансировщик (ЛР 2), staging (ЛР 3), control plane Kubernetes (ЛР 5) | `node1` = 10.10.1.11 |
| `node2` | веб-сервер (ЛР 2), production (ЛР 3), рабочий узел Kubernetes (ЛР 5) | `node2` = 10.10.1.12 |
| Песочница Azure | Сеть и хранилище состояния ЛР 2 (Terraform) | группа `$LAB_RESOURCE_GROUP` |

Узлы доступны только с `workstation` (`ssh node1`). На узлах уже установлен Docker и настроено доверие к реестру GitLab `10.10.1.10:5050`.

## Подключение

Ваше рабочее место — сервер учебного центра (RDP, пользователь «Администратор»). VS Code, Git и расширения на нём установлены, SSH-ключ для входа на стенд настроен.

=== "VS Code (рекомендуется)"

    1. На рабочем столе откройте ярлык **DevOps — практика (devops-sNN)**. VS Code подключится к рабочей VM по SSH.
    2. Терминал: **Терминал → Создать терминал** (`Ctrl+``). Он работает на стенде.
    3. Описания работ углублённого курса — папка `~/course/advanced/docs` (просмотр Markdown — `Ctrl+Shift+V`).

=== "Терминал (SSH)"

    ```powershell
    ssh devops-s01          # имя своего стенда
    ```

## Веб-интерфейсы

Порты открыты только для адреса учебного класса. Откройте в браузере на своём ПК `http://<IP стенда>:<порт>`:

| Порт | Сервис | Работа | Вход |
|---|---|---|---|
| 8929 | GitLab | ЛР 3 | `root` / пароль из `~/.gitlab-root-password` |
| 9090 | Prometheus | ЛР 4 | — |
| 9093 | Alertmanager | ЛР 4 | — |
| 3000 | Grafana | ЛР 4 | `admin` / `devops` |
| 5601 | Kibana | ЛР 4 | — |
| 8000 | «Каталог» на рабочей VM | ЛР 4 | — |
| 8000, 8001, 8002 | «Магазин» (production, staging) и итоговый тест | Итоговая работа | `/admin`: `teacher` / ваш пароль |
| 18080 | Istio ingress (через `kubectl port-forward --address 0.0.0.0`) | ЛР 5 | — |

## Память рабочей VM

У `workstation` 16 ГБ ОЗУ. Одновременно держите запущенным только то, что нужно текущей работе:

| Компонент | Память | Остановить / запустить |
|---|---|---|
| GitLab + Runner | 4-5 ГБ | `cd ~/advanced/lab3/gitlab && docker compose stop` / `start` |
| Prometheus, Grafana и др. | ≈ 1 ГБ | `cd ~/advanced/lab4/monitoring && docker compose stop` / `start` |
| ELK | ≈ 3,5 ГБ | `cd ~/advanced/lab4/elk && docker compose stop` / `start` |
| Minikube `adv` (с Istio) | до 8 ГБ | `minikube stop -p adv` / `minikube start -p adv` |

## Проверка стенда

```bash
cat /var/lib/devops-advanced-ready       # READY <дата>
git --version; docker version --format '{{.Server.Version}}'
helm version --short; kustomize version; istioctl version --remote=false
terraform version | head -1; ansible --version | head -1
ansible all -i ~/labs/lab3/inventory.ini -m ping
ssh node1 docker --version
echo $LAB_RESOURCE_GROUP $STAND_PUBLIC_IP
```

!!! success "Проверка"
    Все команды выполнились без ошибок, узлы отвечают `pong`.
