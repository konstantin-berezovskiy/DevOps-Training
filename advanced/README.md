# DevOps для инженеров. Углублённый уровень

Материалы курса (40 академических часов, 5 модулей по 8 ч: 3 ч теории + 5 ч практики). Стенд и инструменты — те же, что в базовом курсе, с надстройкой `install-advanced.sh`.

| Модуль | Презентация | Лабораторная работа | Демо |
|---|---|---|---|
| 1. Введение в инструменты DevOps, Git | `presentations/Модуль 1 - Инструменты DevOps и Git.pptx` | ЛР 1. Git: репозиторий, ветвление, слияние, bisect, хуки | `labs/demo/m1-git.sh` |
| 2. IaC: Terraform и Ansible | `presentations/Модуль 2 - Terraform и Ansible.pptx` | ЛР 2. Сеть и состояние в Azure, инвентарь (Terraform) и настройка node1/node2 (Ansible) | `labs/demo/m2-iac.sh` |
| 3. CI/CD в GitLab | `presentations/Модуль 3 - GitLab CI-CD.pptx` | ЛР 3. Конвейер: lint, test, build, staging, production | `labs/demo/m3-gitlab-ci.sh` |
| 4. Мониторинг и журналы | `presentations/Модуль 4 - Мониторинг и журналы.pptx` | ЛР 4. Prometheus, Grafana, Alertmanager, ELK | `labs/demo/m4-monitoring.sh` |
| 5. Kubernetes и экосистема | `presentations/Модуль 5 - Kubernetes.pptx` | ЛР 5. kubeadm, Kustomize, Helm, Istio | `labs/demo/m5-kubernetes.sh` |
| Итоговая работа (8 ак. ч.) | — | «Магазин» от кода до production, два варианта: Azure и Hyper-V (`labs/final`); итоговый тест на 30 вопросов | — |

Сквозное приложение — «Каталог» (`labs/app`): Flask, метрики Prometheus, журнал в JSON, тесты pytest, Dockerfile.

## Папки

| Путь | Содержимое |
|---|---|
| `courseware/labs-site/docs` | Описания ЛР (mkdocs-material), на стенде — `~/course/advanced/docs` |
| `labs/` | Файлы и эталонные решения ЛР, на стенде — `~/course/advanced/labs` |
| `labs/check/` | `lab3-check.sh`, `lab5-check.sh` — полный прогон ЛР 3 и ЛР 5 на стенде, `final-run.sh` — этапы 4-8 итоговой работы |
| `labs/final/` | Итоговая работа: `shop` (приложение, чарт, конвейер), `infra` (Terraform / OpenTofu), `ansible`, `monitoring`, `quiz` (итоговый тест), `final-check.sh` (100 баллов) |
| `instructor/` | Для преподавателя: ключ к тесту, решения самостоятельных заданий (только на компьютере преподавателя: в публичный репозиторий и на стенды не попадает) |
| `labs/demo/` | Демонстрации модулей (`./mN-*.sh -l` — список шагов) |
| `presentations/` | `moduleN.py` → PPTX (`build.ps1`) |

## Решения по стенду

| Вопрос | Решение | Почему |
|---|---|---|
| GitLab | GitLab CE 19.7 в Docker на рабочей VM каждого слушателя (`labs/lab3/gitlab`) | Свой экземпляр, реестр и Runner; без учётных записей gitlab.com и лимитов на минуты CI |
| ELK | Один узел Elasticsearch 9.6 на рабочей VM, без TLS (`labs/lab4/elk`), ≈ 3,5 ГБ | Хватает 16 ГБ рабочей VM при остановленном GitLab |
| Серверы ЛР 2 | Новые VM не создаются: веб-серверы и балансировщик — существующие node1/node2 (nginx на портах 8081/8082). Terraform создаёт сеть, NSG и хранилище состояния в песочнице и строит инвентарь из карты серверов | Решение заказчика 21.12.2026: квота vCPU занята стендами, в Sweden Central нет мощностей серии B |
| ЛР 2 без Azure | `labs/lab2-hyperv`: локальные VM Hyper-V (серверы 214 и 223), OpenTofu, Docker вместо облачной сети, PostgreSQL для состояния | Запрос заказчика 24.12.2026; реестры Terraform и OpenTofu из сети учебного центра недоступны, поэтому провайдеры берутся с GitHub |
| ЛР 1, 3, 4, 5 без Azure | Описания `labN-hyperv.md` создаёт `courseware/labs-site/make-hyperv-docs.py` из `labN.md`; файлы работ те же, адреса меняет `sync-local.ps1`. Minikube запускается с 7 ГБ, узлам для kubeadm добавляют второй vCPU | Запрос заказчика 24.12.2026; у рабочей VM 12 ГБ ОЗУ |
| Kubernetes | kubeadm на node1+node2 (containerd, v1.38) + Minikube профиля `adv` (containerd) на рабочей VM | kubeadm — для понимания установки, Minikube — для Helm/Istio без нагрузки на узлы |

Память рабочей VM: одновременно держите только то, что нужно текущей ЛР (см. `docs/stand.md`).

## Подготовка стендов

С ноутбука преподавателя (VM стендов включены, ssh-алиасы `devops-<стенд>`):

```powershell
.\infrastructure\stand\azcli\upgrade-advanced.ps1 -Students t01 -Wait          # стенд преподавателя
.\infrastructure\stand\azcli\upgrade-advanced.ps1 -Students s01,s02 -Wait      # слушатели — не во время занятий
```

Скрипт открывает порты (3000, 5601, 8000, 8929, 9090, 9093, 18080, 20001) для адреса класса, задаёт `STAND_PUBLIC_IP`, ставит Helm 4, Kustomize, istioctl, Docker на узлы, загружает образы и копирует материалы в `~/course/advanced`. Повторный запуск безопасен. Обновить только материалы: `infrastructure/stand/workplace/sync-demo.ps1 -SshHost devops-s01 -Course advanced`.

Проверка стенда после обновления (на рабочей VM, ≈ 10 мин каждая):

```bash
bash ~/course/advanced/labs/lab3/gitlab/gitlab-up.sh && bash ~/course/advanced/labs/check/lab3-check.sh
bash ~/course/advanced/labs/check/lab5-check.sh            # --skip-kubeadm, если кластер уже есть
```

Демонстрации с ноутбука: задача VS Code «Углублённый: демо модуля на стенде t01» или `infrastructure/stand/workplace/demo.ps1 -Course advanced -Module 3`.

## Версии (проверены 21.12.2026)

GitLab CE 19.7, GitLab Runner 19.7, Terraform 1.17 (azurerm ~> 5.0), Prometheus 3.17, Alertmanager 0.35, node_exporter 1.13, Grafana 13.4, cAdvisor 0.61, Elastic Stack 9.6, Kubernetes 1.38, Helm 4.3, Kustomize 5.8, Istio 1.32.
