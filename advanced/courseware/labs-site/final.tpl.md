# Итоговая работа[[hyperv: (Hyper-V)]]. Магазин: от кода до production

**Время:** 8 академических часов · **Стенд:** [[azure:`workstation`, `node1`, `node2`, песочница Azure (`$LAB_RESOURCE_GROUP`)]][[hyperv:локальные VM Hyper-V: `workstation`, `node1`, `node2`]] · **Темы:** Docker, [[azure:Terraform]][[hyperv:OpenTofu]], Ansible, Kubernetes, Helm, GitLab CI/CD, Prometheus, Grafana

!!! info "Два варианта"
[[azure:    Это вариант для стенда в Azure. Для VM Hyper-V на серверах 214 и 223 есть [отдельное описание](final-hyperv.md).]]
[[hyperv:    Это вариант для VM Hyper-V на серверах 214 и 223: `workstation` (192.168.56.10), `node1` (.11), `node2` (.12). Вместо Terraform и Azure — OpenTofu и Docker. Вариант для Azure — [здесь](final.md).]]

## Что вы сделаете

Вы получаете исходный код приложения «Магазин» и пустые серверы. К концу работы приложение работает в вашем кластере Kubernetes, новые версии выпускает конвейер, а о сбоях сообщает мониторинг. Последним вы развернёте в том же кластере «Итоговый тест» и пройдёте его.

```text
 git push ──► GitLab: проверка ─► сборка ─► staging ─► проверка ─► production (вручную)
                                    │          │                      │
                                 реестр        ▼                      ▼
 браузер ─► шлюз :8000/:8001/:8002 ─► кластер Kubernetes (node1 + node2), Ansible + kubeadm
            [[azure:(Terraform)]][[hyperv:(OpenTofu) ]]                   ├─ shop-production: web ─► api ─► PostgreSQL
                                           ├─ shop-staging         └─► Redis ─► worker
                                           └─ quiz: тест + PostgreSQL
 Prometheus ─► метрики узлов и подов ─► Grafana, Alertmanager
```

| Компонент «Магазина» | Что делает |
|---|---|
| `web` | nginx: страница магазина, пересылает `/api` в `api` |
| `api` | Flask: товары и заказы, метрики `/metrics`, пробы `/health` и `/ready` |
| `worker` | берёт заказы из очереди Redis и отмечает выполненными |
| PostgreSQL | товары и заказы |
| Redis | очередь заказов |

## Этапы и баллы

| № | Этап | Время | Баллы |
|---|---|---|---|
| 0 | Подготовка | 20 мин | — |
| 1 | Docker: образы и Compose | 35 мин | 8 |
| 2 | [[azure:Terraform: сеть, правила доступа, шлюз, состояние]][[hyperv:OpenTofu: шлюз, инвентарь, состояние]] | 35 мин | 10 |
| 3 | Ansible: кластер Kubernetes | 35 мин | 12 |
| 4 | Helm: первый выпуск в production | 35 мин | 8 |
| 5 | GitLab CI/CD | 50 мин | 14 |
| 6 | Prometheus и Grafana | 30 мин | 10 |
| 7 | Сбой, поиск причины и откат | 25 мин | 8 |
| 8 | Приложение «Итоговый тест» | 30 мин | 10 |
| 9 | Самостоятельные задания | 65 мин | 20 |
| | **Всего** | **360 мин** | **100** |

Зачёт — от 70 баллов. Баллы считает скрипт `final-check.sh`, его можно запускать после каждого этапа: `./final-check.sh 1` проверит только этап 1.

---

## Этап 0. Подготовка

Освободите память: остановите то, что осталось от предыдущих работ. Данные при этом не удаляются.

```bash
for d in lab3/gitlab lab4/monitoring lab4/elk; do (cd ~/advanced/$d 2>/dev/null && docker compose stop); done
minikube stop -p adv 2>/dev/null; minikube stop 2>/dev/null
docker ps
```

!!! success "Проверка"
    В `docker ps` нет контейнеров, занимающих порты 3000, 5050, 8000-8003, 8088, 8929, 9090 и 9093. Если такие есть, остановите их: `docker stop <имя>`.

Скопируйте файлы работы и загрузите переменные:

```bash
cp -r ~/course/advanced/labs/final ~/final && cd ~/final
source ~/final/env.sh
ls
```

!!! success "Проверка"
    Последняя строка вывода `env.sh`: `[[azure:Стенд: Azure]][[hyperv:Стенд: Hyper-V]]`. Если там другой стенд, откройте [описание для него]([[azure:final-hyperv.md]][[hyperv:final.md]]): адреса узлов у стендов разные.

!!! warning "Новый терминал"
    Команды ниже используют переменные `$WORK`, `$IP`, `$REG` и `KUBECONFIG`. В каждом новом терминале сначала выполните `source ~/final/env.sh`.

[[hyperv:### Память и процессоры узлов

Control plane требует 2 vCPU, у локальных узлов по умолчанию 1. Проверьте:

```bash
for n in node1 node2; do ssh $n 'hostname; nproc; free -m | grep Mem'; done
```

Если процессор один, на **сервере** 214 / 223 откройте PowerShell **от имени администратора** (узлы перезагрузятся, около минуты):

```powershell
Stop-VM devops-node1, devops-node2
Set-VMProcessor devops-node1, devops-node2 -Count 2
Start-VM devops-node1, devops-node2
```

Памяти по 2 ГБ на узел достаточно: со всеми приложениями работы остаётся свободно около 700 МБ. Если поды всё же не помещаются (`Insufficient memory`), при выключенных узлах выполните `Set-VMMemory devops-node1, devops-node2 -StartupBytes 3GB`.

]]Если на узлах уже есть кластер из ЛР 5, удалите его. **Всё, что в нём работает, будет потеряно:**

```bash
for n in node1 node2; do
  ssh $n 'test -f /etc/kubernetes/kubelet.conf || exit 0; sudo kubeadm reset -f
    sudo rm -f /etc/cni/net.d/*flannel*; sudo ip link delete cni0; sudo ip link delete flannel.1; true'
done
```

---

## Этап 1. Docker: образы и Compose

### 1.1. Код и Dockerfile

```bash
cd $WORK/shop && tree -I chart
cat backend/Dockerfile web/Dockerfile compose.yaml
```

Найдите в файлах ответы:

- почему `requirements.txt` копируется раньше кода;
- от какого пользователя работает контейнер;
- почему `api` и `worker` используют один образ;
- чего ждёт `api` перед запуском (`depends_on`).

### 1.2. Сборка и запуск

```bash
docker compose up -d --build
docker compose ps
curl -s http://localhost:8088/ready; echo
```

!!! success "Проверка"
    Пять контейнеров в состоянии `Up`, ответ `{"status":"ready"}`. Страница `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:8088` [[azure:доступна с рабочей VM; с вашего ПК порт закрыт в NSG — откройте его через вкладку **Ports** в VS Code]][[hyperv:открывается в браузере на сервере]].

Сделайте заказ и посмотрите, как его обработает `worker`:

```bash
curl -s -H 'Content-Type: application/json' -d '{"item_id":2,"qty":3}' http://localhost:8088/api/orders; echo
sleep 1; curl -s http://localhost:8088/api/orders | jq
```

!!! success "Проверка"
    У заказа `"status": "done"`.

### 1.3. Что будет, если остановить обработчик

```bash
docker compose stop worker
curl -s -H 'Content-Type: application/json' -d '{"item_id":1}' http://localhost:8088/api/orders; echo
curl -s http://localhost:8088/api/orders | jq '.[0].status'
docker compose exec redis redis-cli llen orders
docker compose start worker; sleep 2
curl -s http://localhost:8088/api/orders | jq '.[0].status'
```

Заказ принят и ждёт в очереди (`new`), а после запуска обработчика выполнен (`done`). Поэтому `api` и `worker` можно обновлять и масштабировать независимо.

### 1.4. Тесты

Тестам нужны PostgreSQL и Redis, берём их из Compose. Обработчик на это время останавливаем, иначе он заберёт заказ раньше теста:

```bash
docker compose stop worker
docker run --rm --network shop_default -v $PWD/backend:/src:ro \
  -e DATABASE_URL=postgresql://shop:shop@db:5432/shop -e REDIS_URL=redis://redis:6379/0 \
  python:3.12-slim sh -c 'cp -r /src /tmp/b && cd /tmp/b && pip install -q -r requirements-dev.txt && pytest -q -p no:cacheprovider'
```

!!! success "Проверка"
    `7 passed`.

Остановите Compose: дальше приложение живёт в кластере.

```bash
docker compose down -v
cd $WORK && ./final-check.sh 1
```

---

## Этап 2. [[azure:Terraform: сеть, правила доступа, шлюз, состояние]][[hyperv:OpenTofu: шлюз, инвентарь, состояние]]

[[azure:Terraform создаст в песочнице сеть с группой безопасности, на рабочей VM — шлюз (nginx в Docker), а из описания серверов — инвентарь Ansible.]][[hyperv:OpenTofu создаст на рабочей VM входной шлюз (nginx в Docker) и из описания серверов — инвентарь Ansible. VM уже есть, их код не создаёт, а описывает.]] Состояние хранится удалённо с первого запуска.

```bash
cd $WORK/infra/[[azure:azure]][[hyperv:hyperv]] && tree .. && cat main.tf versions.tf
cat ../modules/gateway/main.tf ../modules/gateway/gateway.conf.tftpl
```

### 2.1. Хранилище состояния

[[azure:```bash
az login --identity --output none
terraform -chdir=state init && terraform -chdir=state apply
cat state.hcl
```

!!! success "Проверка"
    Создана учётная запись хранения `tfstate...`, в `state.hcl` три параметра.]][[hyperv:Состояние хранит PostgreSQL в контейнере, только на `127.0.0.1:5434`:

```bash
tofu -chdir=state init && tofu -chdir=state apply
docker ps --filter name=final-tfstate
```

!!! success "Проверка"
    Контейнер `final-tfstate` в состоянии `healthy`, создан файл `state.hcl` со строкой подключения. В нём пароль, поэтому он указан в `.gitignore`.]]

### 2.2. Применение

[[azure:```bash
echo "admin_cidr = \"$(curl -s ifconfig.me)/32\"" > terraform.tfvars
terraform init -backend-config=state.hcl
terraform plan -out=final.tfplan
terraform apply final.tfplan
```]][[hyperv:```bash
tofu init -backend-config=state.hcl
tofu plan -out=final.tfplan
tofu apply final.tfplan
```]]

!!! success "Проверка"
    Добавлено ресурсов: [[azure:8]][[hyperv:4]]. В выводе `urls` три адреса: production, staging и quiz.

### 2.3. Что получилось

```bash
[[azure:terraform]][[hyperv:tofu]] state list
cat $WORK/ansible/inventory.ini
docker exec final-gateway cat /etc/nginx/conf.d/default.conf
curl -s -o /dev/null -w '%{http_code}\n' http://$IP:8000/
```
[[azure:
Правила группы безопасности в Azure:

```bash
az network nsg rule list -g $LAB_RESOURCE_GROUP --nsg-name final-nsg --query "[].{name:name, port:destinationPortRange, source:sourceAddressPrefix}" -o table
```
]]
!!! success "Проверка"
    Код ответа `502`: шлюз работает, но кластера за ним ещё нет. В инвентаре группы `control` и `worker`.

```bash
cd $WORK && ./final-check.sh 2
```

---

## Этап 3. Ansible: кластер Kubernetes

### 3.1. Плейбук

```bash
cd $WORK/ansible && tree . && cat site.yml group_vars/all.yml
cat roles/node/tasks/main.yml roles/control/tasks/main.yml roles/worker/tasks/main.yml
ansible all -m ping
```

!!! success "Проверка"
    `node1` и `node2` ответили `pong`. Если `UNREACHABLE`, посмотрите адреса в `inventory.ini`: должны быть [[azure:`10.10.1.11` и `10.10.1.12`]][[hyperv:`192.168.56.11` и `192.168.56.12`]].

| Роль | Что делает |
|---|---|
| `node` | параметры ядра, своп, containerd, доверие реестру GitLab, пакеты kubeadm / kubelet / kubectl |
| `node_exporter` | метрики ОС для Prometheus |
| `control` | `kubeadm init`, сеть Flannel, хранилище local-path, доступ для Prometheus, kubeconfig на рабочую VM |
| `worker` | `kubeadm join` |

### 3.2. Запуск

```bash
ansible-playbook site.yml
```

Плейбук работает 2-8 минут, дольше всего загружаются пакеты и образы.

!!! success "Проверка"
    ```bash
    kubectl get nodes -o wide
    kubectl get pods -A
    kubectl get storageclass
    ```
    Оба узла `Ready`, все поды `Running` (до минуты после установки), `local-path` помечен `(default)`.

### 3.3. Идемпотентность

```bash
ansible-playbook site.yml | tail -5
```

!!! success "Проверка"
    В итоговых строках `changed=0`. `kubeadm init` не выполнился второй раз благодаря `creates`, а `kubeadm join` — благодаря проверке `stat`.

```bash
cd $WORK && ./final-check.sh 3
```

---

## Этап 4. Helm: первый выпуск в production

### 4.1. GitLab и реестр

```bash
[ -d ~/advanced/lab3/gitlab ] || { mkdir -p ~/advanced/lab3 && cp -r ~/course/advanced/labs/lab3/gitlab ~/advanced/lab3/; }
cd ~/advanced/lab3/gitlab && ./gitlab-up.sh
```

Откройте GitLab: `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:8929`, вход `root`, пароль — в конце вывода скрипта.

1. **New project → Create blank project**. Имя `shop`, владелец `root`, видимость **Private**, флажок **Initialize repository with a README** снимите.
2. В проекте: **Settings → Repository → Deploy tokens → Add token**. Имя строго `gitlab-deploy-token`, право `read_registry`. Токен с таким именем GitLab сам передаёт в задания конвейера.
3. Скопируйте имя пользователя и токен: показывают их один раз.

```bash
export DEPLOY_USER='gitlab+deploy-token-1'      # подставьте своё имя пользователя
read -rsp 'Токен: ' DEPLOY_PASSWORD; export DEPLOY_PASSWORD; echo
```

### 4.2. Образы в реестр

```bash
docker login -u root $IP:5050       # пароль root: cat ~/.gitlab-root-password
for c in backend web; do docker tag shop-$c:1.0 $REG/$c:1.0 && docker push $REG/$c:1.0; done
```

!!! success "Проверка"
    В проекте **Deploy → Container Registry** два репозитория: `backend` и `web`.

### 4.3. Чарт

```bash
cd $WORK/shop/chart && tree . && cat values.yaml values-production.yaml templates/api.yaml
helm lint . -f values-production.yaml
helm template shop . -f values-production.yaml | grep -E '^kind|^  name:' | head -40
```

Обратите внимание: пароль базы чарт создаёт сам и при обновлении берёт прежний (`lookup` в `secrets.yaml`), а изменение ConfigMap перезапускает поды (`checksum/config`).

### 4.4. Установка

```bash
helm upgrade --install shop . -n shop-production --create-namespace -f values-production.yaml \
  --set image.registry=$REG --set image.tag=1.0 \
  --set image.user="$DEPLOY_USER" --set image.password="$DEPLOY_PASSWORD" --wait --timeout 5m
kubectl -n shop-production get pods,svc,pvc -o wide
curl -s http://$IP:8000/health; echo
```

!!! success "Проверка"
    Все поды `Running` и `READY 1/1`, том `Bound`, в ответе `"env":"production"`. Страница магазина: `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:8000`, шапка зелёная. Закажите товар: через несколько секунд статус станет «выполнен».

### 4.5. Данные переживают удаление пода

```bash
kubectl -n shop-production delete pod shop-db-0
kubectl -n shop-production wait --for=condition=Ready pod/shop-db-0 --timeout=90s
curl -s http://$IP:8000/api/orders | jq length
```

Заказы на месте: StatefulSet создал под с тем же именем и томом.

```bash
cd $WORK && ./final-check.sh 4
```

---

## Этап 5. GitLab CI/CD

### 5.1. Раннер и переменная

Если раннер уже зарегистрирован в ЛР 3, переходите к пункту 2.

1. **Admin → CI/CD → Runners → Create instance runner**, включите **Run untagged jobs**, скопируйте токен `glrt-...`:

    ```bash
    cd ~/advanced/lab3/gitlab && ./gitlab-up.sh register glrt-XXXXXXXXXXXXXXXX
    ```

2. В проекте `shop`: **Settings → CI/CD → Variables → Add variable**. Тип **File**, ключ `KUBECONFIG`, флажок **Protect variable** включён, значение — содержимое файла:

    ```bash
    cat ~/.kube/final
    ```

!!! warning "Права администратора"
    Этот kubeconfig даёт полный доступ к кластеру. В рабочем проекте для конвейера создают отдельный ServiceAccount с правами только на свои пространства имён.

### 5.2. Конвейер

```bash
cd $WORK/shop && cat .gitlab-ci.yml
git init -b main && git add . && git commit -m "feat: магазин и конвейер"
git remote add origin http://$IP:8929/root/shop.git
git push -u origin main         # root и пароль из ~/.gitlab-root-password
```

Откройте **Build → Pipelines**:

| Стадия | Задания |
|---|---|
| `check` | `lint` (ruff), `chart` (helm lint), `test` (pytest с настоящими PostgreSQL и Redis) |
| `build` | образы `backend` и `web` с тегом — хешем коммита |
| `staging` | `helm upgrade` в `shop-staging` |
| `verify` | staging отвечает, версия совпадает с коммитом, заказ принимается |
| `production` | то же, что staging, но по кнопке |

!!! success "Проверка"
    Все стадии до `verify` зелёные (4-7 минут), `deploy_production` ждёт запуска. Магазин staging с оранжевой шапкой: `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:8001`.

### 5.3. Production

Нажмите ▶ у задания `deploy_production`, дождитесь завершения и проверьте:

```bash
curl -s http://$IP:8000/health | jq .version
git rev-parse --short=8 HEAD
helm history shop -n shop-production
```

!!! success "Проверка"
    Версия совпадает с хешем коммита, в истории две ревизии: ваша ручная и выпуск конвейера. Заказы, сделанные раньше, сохранились.

```bash
cd $WORK && ./final-check.sh 5
```

---

## Этап 6. Prometheus и Grafana

Мониторинг работает на рабочей VM, вне кластера: так он заметит и сбой самого кластера.

```bash
cd $WORK/monitoring && cat prometheus.yml.tpl rules/final.yml setup.sh
./setup.sh
docker compose up -d
```

`setup.sh` берёт из кластера сертификат и токен ServiceAccount `prometheus`. С ними Prometheus находит поды с аннотацией `prometheus.io/scrape` и читает их метрики через API-сервер.

!!! success "Проверка"
    `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:9090/targets` — через минуту все цели **UP**: два узла и поды `api`, `worker` обоих окружений.

Дайте нагрузку на 5 минут в отдельном терминале:

```bash
source ~/final/env.sh && $WORK/load.sh http://$IP:8000 300
```

Откройте Grafana: `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:3000`, вход `admin` / `devops`, дашборд **Итоговая работа → Итоговая работа: магазин и кластер**.

!!! success "Проверка"
    На графиках видны запросы и заказы production, доля ошибок равна нулю, в таблице версий — хеш вашего коммита.

Выполните в Prometheus запросы и объясните результат:

```promql
sum by (env, endpoint) (rate(app_requests_total[2m]))
histogram_quantile(0.95, sum by (le, env) (rate(app_request_duration_seconds_bucket[2m])))
```

```bash
cd $WORK && ./final-check.sh 6
```

---

## Этап 7. Сбой, поиск причины и откат

### 7.1. Новая версия с ошибкой

В новую версию попадёт дефект: 30 % запросов списка товаров завершаются ошибкой.

```bash
cd $WORK/shop
sed -i 's/^failRate:.*/failRate: "0.3"/' chart/values.yaml && git diff
git commit -am "feat: новая версия каталога" && git push
```

Дождитесь конвейера и запустите `deploy_production`. Все проверки зелёные: задание `smoke_staging` не обращается к `/api/items`, поэтому дефект не заметило.

### 7.2. Обнаружение

```bash
$WORK/load.sh http://$IP:8000 300 &
cd $WORK/monitoring && docker compose logs -f alert-receiver     # выход — Ctrl+C
```

!!! success "Проверка"
    Через 2-3 минуты приходит `[FIRING] ShopHighErrorRate: «Магазин» (production): ошибок ...%`. То же видно на `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:9093` и на графике «Доля ошибок 5xx».

### 7.3. Причина

```bash
curl -sG http://localhost:9090/api/v1/query --data-urlencode 'query=sum by (endpoint, status) (rate(app_requests_total{env="production",status=~"5.."}[2m]))' | jq -r '.data.result[] | "\(.metric.endpoint) \(.metric.status) \(.value[1])"'
kubectl -n shop-production logs deploy/shop-api --tail=200 | grep ERROR | tail -3
helm history shop -n shop-production
```

Ошибки даёт только `/api/items`, и начались они с последней ревизии.

### 7.4. Откат

Сначала восстановите работу, потом исправляйте код:

```bash
helm rollback shop -n shop-production --wait
helm history shop -n shop-production
curl -s http://$IP:8000/health | jq .version
```

!!! success "Проверка"
    В истории новая ревизия с описанием `Rollback to ...`, версия прежняя. Через 2-3 минуты приходит `[RESOLVED]`.

Затем уберите дефект из репозитория, иначе следующий выпуск вернёт его:

```bash
cd $WORK/shop && git revert --no-edit HEAD && git push
```

После конвейера запустите `deploy_production`.

!!! question "Подумайте"
    Какую проверку добавить в `smoke_staging`, чтобы такой дефект не дошёл до production?

```bash
cd $WORK && ./final-check.sh 7
```

---

## Этап 8. Приложение «Итоговый тест»

В этом же кластере разверните второе приложение: итоговый тест курса (30 вопросов, PostgreSQL, результат в PDF). Здесь — краткий путь с пояснениями, полная инструкция — на странице [Итоговый тест: установка](final-quiz.md).

```bash
cd $WORK/quiz && cat Dockerfile k8s/*.yaml
docker build -t $REG/quiz:1.0 . && docker push $REG/quiz:1.0
```

Пространство имён и секреты. Пароль преподавателя придумайте сами, он не хранится в файлах:

```bash
kubectl create namespace quiz
kubectl -n quiz create secret docker-registry quiz-registry \
  --docker-server=$IP:5050 --docker-username="$DEPLOY_USER" --docker-password="$DEPLOY_PASSWORD"
read -rsp 'Пароль преподавателя: ' TP; echo
kubectl -n quiz create secret generic quiz-secrets \
  --from-literal=db-password="$(openssl rand -hex 12)" --from-literal=admin-password="$TP"; unset TP
```

Установка с Kustomize:

```bash
cd k8s && kustomize edit set image quiz=$REG/quiz:1.0 && kubectl diff -k . ; kubectl apply -k .
kubectl -n quiz rollout status deploy/quiz --timeout=180s
curl -s http://$IP:8002/ready; echo
```

!!! success "Проверка"
    Ответ `{"status":"ready"}`. Откройте `http://[[azure:<IP стенда>]][[hyperv:192.168.56.10]]:8002`.

Пройдите тест: 45 минут, зачёт от 70 %. В конце нажмите **Скачать PDF** и передайте файл преподавателю. Все результаты — на странице `/admin`, пользователь `teacher`.

```bash
cd $WORK && ./final-check.sh 8
```

---

## Этап 9. Самостоятельные задания

Здесь нет готовых команд. Каждое задание — 5 баллов, проверка: `./final-check.sh 9`.

**А. [[azure:Terraform]][[hyperv:OpenTofu]].** Откройте Grafana через шлюз на порту 8003, изменив только код в `infra/`. Сейчас каждый маршрут ведёт на NodePort всех узлов, а Grafana работает на рабочей VM, порт 3000. Продумайте, как описать такой маршрут, не сломав существующие. План после применения не должен показывать изменений.

**Б. Kubernetes и Helm.** Добавьте в чарт PodDisruptionBudget для `api`, чтобы при обслуживании узла оставался хотя бы один под. В окружениях с одной репликой он создаваться не должен. Выпустите изменение через конвейер.

**В. Kubernetes.** Добавьте в чарт CronJob, который раз в сутки сохраняет копию базы (`pg_dump`) на отдельный том. Пароль берите из существующего секрета. Запустите задание вручную, не дожидаясь расписания, и убедитесь, что файл не пустой. Подсказка: том `local-path` создаётся только при запуске первого пода, который его использует, а Helm в конвейере ждёт готовности всех ресурсов выпуска.

**Г. Prometheus.** Напишите оповещение: в очереди больше 20 заказов дольше минуты. Докажите, что оно срабатывает: остановите `worker` и создайте нагрузку, затем верните всё как было.

---

## Сдача работы

```bash
cd $WORK && ./final-check.sh | tee final-result.txt
```

Покажите преподавателю итог скрипта, страницу конвейера в GitLab, дашборд Grafana и PDF с результатом теста.

## Очистка

Выполняйте только после сдачи. **Кластер, базы и результаты теста будут удалены.**

```bash
cd $WORK/monitoring && docker compose down -v
cd $WORK/ansible && ansible-playbook reset.yml -e confirm=yes
[[azure:cd $WORK/infra/azure && terraform destroy && terraform -chdir=state destroy]][[hyperv:cd $WORK/infra/hyperv && tofu destroy && tofu -chdir=state destroy]]
cd ~/advanced/lab3/gitlab && docker compose stop
```

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `kubectl`: `connection refused ... localhost:8080` | Не загружены переменные: `source ~/final/env.sh` |
| [[azure:`terraform apply`]][[hyperv:`tofu apply`]]: `port is already allocated` | Порт 8000-8002 занят контейнером другой работы: `docker ps`, затем `docker stop <имя>` и повторите |
| `ansible all -m ping`: `UNREACHABLE`, в инвентаре адреса [[azure:`192.168.56.x`]][[hyperv:`10.10.1.x`]] | Этап 2 выполнен по описанию другого стенда. Выполните `source ~/final/env.sh` и этап 2 по этому описанию: инвентарь создастся заново |
[[hyperv:| `tofu` спрашивает значение `var.host_ip` | Не загружены переменные: прервите команду (Ctrl+C) и выполните `source ~/final/env.sh` |
| `Вариант Hyper-V запущен на другом стенде` | Вы на стенде Azure. Работайте по [описанию для Azure](final.md) |
]]| `Backend initialization required` | Выполните `init -backend-config=state.hcl` |
| Плейбук остановился на загрузке пакетов или образов | Сбой сети: запустите `ansible-playbook site.yml` ещё раз, готовые шаги пропустятся |
| `kubeadm init`: `[ERROR NumCPU]` | [[azure:На узле один vCPU, сообщите преподавателю]][[hyperv:Добавьте узлам второй vCPU, см. этап 0]] |
| `ImagePullBackOff`: `401` или `403` | Неверный токен развёртывания: повторите команду Helm с правильными `DEPLOY_USER` и `DEPLOY_PASSWORD` |
| `ImagePullBackOff`: `server gave HTTP response to HTTPS client` | Узел не доверяет реестру: повторите `ansible-playbook site.yml --tags node` |
| Задание конвейера: `imagePullSecrets` не создан, поды `ErrImagePull` | Токен назван не `gitlab-deploy-token`: переменные `CI_DEPLOY_USER` и `CI_DEPLOY_PASSWORD` пусты |
| Задание `deploy_*`: `Kubernetes cluster unreachable` | Нет переменной `KUBECONFIG`, её тип не **File** или ветка не защищена |
| Под `Pending`: `Insufficient memory` | [[azure:Удалите ненужные поды других работ]][[hyperv:Увеличьте память узлов, см. этап 0]] |
| Цели Prometheus `401 Unauthorized` | Кластер пересоздан: `./setup.sh && docker compose restart prometheus` |
