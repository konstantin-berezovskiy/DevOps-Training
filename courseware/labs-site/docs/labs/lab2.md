# ЛР 2. Развёртывание приложений в Kubernetes (Minikube)

**Время:** 6 академических часов · **Стенд:** `workstation` · **Модуль:** 2. Kubernetes

## Цели

После выполнения работы вы сможете:

- запустить локальный кластер Minikube и работать с ним через `kubectl`;
- описывать Pod, Deployment и Service в манифестах YAML и применять их декларативно;
- открыть приложение внутри кластера (ClusterIP) и снаружи (NodePort, port-forward);
- вынести настройки в ConfigMap и Secret, добавить пробы и ограничения ресурсов;
- масштабировать приложение, выкатить новую версию и откатить неудачное обновление;
- развернуть eShopOnWeb (витрину и Public API) в отдельном пространстве имён.

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка кластера и образов | 25 мин |
| 1 | kubectl и Pod | 40 мин |
| 2 | Deployment и ReplicaSet | 35 мин |
| 3 | Service: доступ к приложению | 40 мин |
| 4 | ConfigMap, Secret, пробы и ресурсы | 40 мин |
| 5 | Обновление и откат | 35 мин |
| 6 | eShopOnWeb в Kubernetes | 45 мин |
| 7 | Очистка и самопроверка | 10 мин |

Готовые манифесты лежат в папке курса `labs/lab2` (эталон). Старайтесь сначала писать их сами.

---

## Задание 0. Подготовка кластера и образов

### 0.1. Запуск Minikube

```bash
mkdir -p ~/labs/lab2 && cd ~/labs/lab2
minikube start --driver=docker --cpus=2 --memory=6g
kubectl get nodes
```

!!! info "Первый запуск занимает 2–3 минуты"
    Minikube скачивает образ узла (`kicbase`, около 0,5 ГБ) и запускает «узел» Kubernetes как контейнер Docker на `workstation`. Повторный `minikube start` проходит за 30–40 секунд.

Дождитесь, пока узел станет `Ready`:

```bash
kubectl wait --for=condition=Ready node/minikube --timeout=120s
kubectl cluster-info
kubectl get pods -A        # системные компоненты: etcd, apiserver, coredns...
```

Включите сбор метрик (понадобится для `kubectl top` и HPA):

```bash
minikube addons enable metrics-server
```

### 0.2. Образы для кластера

Кластер Minikube работает в своём контейнере и **не видит** образы из Docker на `workstation`. Их нужно загрузить в кластер.

Соберите образы учебного приложения версий 1.0 и 2.0:

```bash
cd ~/labs/lab1/app
docker build -t hello:1.0 .
cat > Dockerfile.v2 <<'EOF'
FROM hello:1.0
ENV APP_VERSION=2.0 APP_COLOR=green
EOF
docker build -t hello:2.0 -f Dockerfile.v2 .
docker images | grep -E "hello|eshop"
```

Образы `eshopweb:1.0` и `eshoppublicapi:1.0` остались после ЛР 1. Если их нет, соберите заново (5–7 минут, можно параллельно с заданием 1):

```bash
cd ~/labs/lab1/eshop && docker compose -f compose.lab.yaml build
```

Загрузите образы в кластер:

```bash
minikube image load hello:1.0 hello:2.0
minikube image load eshopweb:1.0 eshoppublicapi:1.0     # 1–2 минуты
minikube image ls | grep -E "hello|eshop"
```

!!! success "Проверка задания 0"
    `kubectl get nodes` показывает узел `minikube` в статусе `Ready`, `minikube image ls` выводит четыре образа.

---

## Задание 1. kubectl и Pod

### 1.1. Как устроен kubectl

```bash
kubectl config get-contexts      # текущий кластер и пользователь
kubectl api-resources | head -20 # типы объектов и их сокращения
kubectl explain pod.spec.containers | head -30
```

`kubectl explain` — встроенная справка по полям манифеста. Пользуйтесь ей вместо поиска в интернете.

### 1.2. Pod императивно

```bash
kubectl run web --image=nginx:alpine --port=80
kubectl get pods -o wide
kubectl describe pod web          # события внизу: Scheduled, Pulling, Started
kubectl logs web
kubectl exec -it web -- sh -c 'hostname; wget -qO- localhost | head -4'
```

Обратите внимание на IP пода в `-o wide`: это адрес во внутренней сети кластера, с `workstation` он недоступен.

### 1.3. Pod декларативно

Создайте манифест:

```yaml title="~/labs/lab2/pod.yaml"
apiVersion: v1
kind: Pod
metadata:
  name: hello-pod
  labels:
    app: hello
    tier: demo
spec:
  containers:
    - name: hello
      image: hello:1.0
      ports:
        - containerPort: 5000
```

```bash
cd ~/labs/lab2
kubectl apply -f pod.yaml
kubectl get pods --show-labels
kubectl get pods -l tier=demo
kubectl port-forward pod/hello-pod 5000:5000 &
curl -s localhost:5000/health; kill %1
```

### 1.4. Что происходит при удалении пода

```bash
kubectl delete pod hello-pod web
kubectl get pods
```

Поды исчезли и **не вернулись**: «голый» Pod никто не восстанавливает. Для этого нужен контроллер — Deployment.

!!! success "Проверка задания 1"
    Вы запустили под императивно и из манифеста, посмотрели его события, журнал и выполнили команду внутри. После удаления подов `kubectl get pods` пуст.

---

## Задание 2. Deployment и ReplicaSet

### 2.1. Первый Deployment

```yaml title="~/labs/lab2/deployment.yaml"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
  labels:
    app: hello
spec:
  replicas: 3
  selector:
    matchLabels:
      app: hello
  template:
    metadata:
      labels:
        app: hello
    spec:
      containers:
        - name: hello
          image: hello:1.0
          ports:
            - containerPort: 5000
```

```bash
kubectl apply -f deployment.yaml
kubectl get deploy,rs,pods -l app=hello
```

Deployment создал ReplicaSet, а ReplicaSet — три пода. Имена подов содержат хеш шаблона.

### 2.2. Самовосстановление

В одном терминале наблюдайте за подами:

```bash
kubectl get pods -l app=hello -w
```

Во втором терминале удалите один под:

```bash
kubectl delete pod $(kubectl get pods -l app=hello -o name | head -1)
```

ReplicaSet сразу создаёт замену: желаемое состояние (3 реплики) восстановлено. Остановите наблюдение `Ctrl+C`.

### 2.3. Масштабирование

```bash
kubectl scale deployment hello --replicas=5
kubectl get pods -l app=hello
kubectl scale deployment hello --replicas=3
```

!!! tip "Императивно или декларативно"
    `kubectl scale` быстро меняет число реплик, но в файле осталось `replicas: 3`. Следующий `kubectl apply -f deployment.yaml` вернёт значение из файла. В реальных проектах источник истины — манифесты в Git.

!!! success "Проверка задания 2"
    `kubectl get deploy hello` показывает `READY 3/3`; удалённый под заменён новым.

---

## Задание 3. Service: доступ к приложению

### 3.1. ClusterIP: доступ внутри кластера

```bash
kubectl expose deployment hello --port=80 --target-port=5000 --name=hello-internal
kubectl get svc hello-internal
kubectl get endpointslices -l kubernetes.io/service-name=hello-internal
```

Проверьте из временного пода, что сервис доступен по имени и нагрузка распределяется между подами:

```bash
kubectl run curl --image=curlimages/curl --rm -it --restart=Never -- \
  sh -c 'for i in 1 2 3 4 5 6; do curl -s hello-internal | grep -o "<b>hello-[^<]*"; done'
```

Каждый ответ приходит от одного из трёх подов (имя пода — это hostname контейнера).

### 3.2. NodePort: доступ снаружи кластера

```yaml title="~/labs/lab2/service.yaml"
apiVersion: v1
kind: Service
metadata:
  name: hello
spec:
  type: NodePort
  selector:
    app: hello
  ports:
    - port: 80          # порт сервиса внутри кластера
      targetPort: 5000  # порт контейнера
      nodePort: 30080   # порт на узле (30000-32767)
```

```bash
kubectl apply -f service.yaml
kubectl get svc hello
curl -s http://$(minikube ip):30080/health
minikube service hello --url
```

### 3.3. Открыть приложение в браузере

Узел Minikube доступен только с `workstation`. Чтобы открыть приложение в браузере своего ПК, пробросьте порт на внешний интерфейс `workstation`:

```bash
kubectl port-forward --address 0.0.0.0 svc/hello 8080:80 > /dev/null &
```

Откройте `http://<IP workstation>:8080` и обновите страницу несколько раз.

!!! question "Почему имя пода в браузере не меняется?"
    `port-forward` подключается к **одному** поду сервиса. Балансировку между подами показывает `curl` из кластера (шаг 3.1) или NodePort.

Остановите проброс: `kill %1` (или `pkill -f port-forward`).

!!! success "Проверка задания 3"
    `curl` на `$(minikube ip):30080` возвращает `{"status":"ok"...}`, страница открывается в браузере через порт 8080.

---

## Задание 4. ConfigMap, Secret, пробы и ресурсы

### 4.1. Настройки вне образа

```yaml title="~/labs/lab2/config.yaml"
apiVersion: v1
kind: ConfigMap
metadata:
  name: hello-config
data:
  APP_COLOR: purple
  APP_VERSION: "1.0-config"
---
apiVersion: v1
kind: Secret
metadata:
  name: hello-secret
type: Opaque
stringData:
  API_TOKEN: s3cr3t-token
```

```bash
kubectl apply -f config.yaml
kubectl get configmap hello-config -o yaml
kubectl get secret hello-secret -o jsonpath='{.data.API_TOKEN}'; echo
kubectl get secret hello-secret -o jsonpath='{.data.API_TOKEN}' | base64 -d; echo
```

!!! warning "Secret — не шифрование"
    Значения Secret хранятся в base64, его может прочитать любой, у кого есть права на чтение секретов. В продакшене включают шифрование etcd, ограничивают RBAC и используют внешние хранилища (Azure Key Vault, HashiCorp Vault). Секреты не коммитят в Git.

### 4.2. Deployment с настройками, пробами и ресурсами

Обновите `deployment.yaml` (или создайте `deployment-v2.yaml`):

```yaml title="~/labs/lab2/deployment-v2.yaml"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
  labels:
    app: hello
spec:
  replicas: 3
  revisionHistoryLimit: 5
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  selector:
    matchLabels:
      app: hello
  template:
    metadata:
      labels:
        app: hello
    spec:
      containers:
        - name: hello
          image: hello:1.0
          ports:
            - containerPort: 5000
          envFrom:
            - configMapRef:
                name: hello-config
          env:
            - name: API_TOKEN
              valueFrom:
                secretKeyRef:
                  name: hello-secret
                  key: API_TOKEN
          readinessProbe:
            httpGet: { path: /health, port: 5000 }
            initialDelaySeconds: 2
            periodSeconds: 5
          livenessProbe:
            httpGet: { path: /health, port: 5000 }
            initialDelaySeconds: 10
            periodSeconds: 10
          resources:
            requests: { cpu: 50m, memory: 64Mi }
            limits: { cpu: 250m, memory: 128Mi }
```

```bash
kubectl apply -f deployment-v2.yaml
kubectl rollout status deployment hello
curl -s http://$(minikube ip):30080 | grep -o "Версия: <b>[^<]*"
kubectl exec deploy/hello -- printenv API_TOKEN
```

Версия на странице теперь `1.0-config`, цвет фиолетовый: настройки пришли из ConfigMap, а образ не менялся.

### 4.3. Изменение ConfigMap

```bash
kubectl patch configmap hello-config -p '{"data":{"APP_COLOR":"teal"}}'
curl -s http://$(minikube ip):30080 | grep -o "цвет: <b>[^<]*"   # всё ещё purple
kubectl rollout restart deployment hello
kubectl rollout status deployment hello
curl -s http://$(minikube ip):30080 | grep -o "цвет: <b>[^<]*"   # teal
```

Если в ответе ещё старый цвет, повторите `curl` через 20–30 секунд: `rollout status` завершается, когда новые поды готовы, но старые ещё до 30 с находятся в `Terminating` и могут получать запросы.

!!! info "Переменные окружения читаются при старте контейнера"
    Изменение ConfigMap не попадает в работающие поды через `env`/`envFrom`. Нужен перезапуск (`rollout restart`). ConfigMap, подключённый как том, обновляется в файлах автоматически, но приложение должно само перечитать файл.

### 4.4. Ресурсы и метрики

```bash
kubectl describe node minikube | grep -A8 "Allocated resources"
kubectl top pods -l app=hello      # если пусто, подождите минуту: metrics-server собирает данные
```

!!! success "Проверка задания 4"
    Страница показывает версию `1.0-config` и цвет `teal`, `kubectl get pods` показывает поды `1/1 Running` (readiness-проба прошла), `kubectl top pods` выводит потребление.

---

## Задание 5. Обновление и откат

### 5.1. Rolling update на версию 2.0

В версии 2.0 значения по умолчанию другие, но ConfigMap их переопределяет. Чтобы увидеть новую версию, уберите из ConfigMap `APP_VERSION`:

```bash
kubectl patch configmap hello-config --type=json -p '[{"op":"remove","path":"/data/APP_VERSION"}]'
```

В одном терминале запустите опрос сервиса:

```bash
while true; do curl -s http://$(minikube ip):30080/health; echo; sleep 0.5; done
```

Во втором выполните обновление:

```bash
kubectl set image deployment/hello hello=hello:2.0
kubectl annotate deployment/hello kubernetes.io/change-cause="Версия 2.0" --overwrite
kubectl rollout status deployment hello
```

В первом терминале ответы постепенно меняются с `1.0` на `2.0` **без ошибок**: новые поды получают трафик только после readiness-пробы, а старые удаляются по одному (`maxUnavailable: 0`).

```bash
kubectl rollout history deployment hello
kubectl get rs -l app=hello        # старый ReplicaSet остался с 0 реплик — для отката
```

### 5.2. Неудачное обновление

```bash
kubectl set image deployment/hello hello=hello:3.0     # такого образа нет
kubectl annotate deployment/hello kubernetes.io/change-cause="Версия 3.0 (ошибка)" --overwrite
kubectl rollout status deployment hello --timeout=60s
kubectl get pods -l app=hello
```

Новый под в статусе `ErrImagePull` / `ImagePullBackOff`, но **три старых пода работают**, и сервис продолжает отвечать: стратегия не удаляет старые поды, пока новые не готовы.

```bash
kubectl describe pod $(kubectl get pods -l app=hello --field-selector=status.phase=Pending -o name | head -1) | tail -5
```

### 5.3. Откат

```bash
kubectl rollout undo deployment hello
kubectl rollout status deployment hello
kubectl rollout history deployment hello
kubectl get deployment hello -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

Остановите опрос `Ctrl+C`.

!!! success "Проверка задания 5"
    Deployment снова на образе `hello:2.0`, все поды `Running`, в `rollout history` видны ревизии с причинами изменений.

---

## Задание 6. eShopOnWeb в Kubernetes

Развернём витрину и Public API из ЛР 1 в отдельном пространстве имён `eshop`. Конфигурация повторяет `compose.lab.yaml`: те же образы и переменные окружения.

### 6.1. Пространство имён и настройки

```bash
mkdir -p ~/labs/lab2/eshop && cd ~/labs/lab2/eshop
```

```yaml title="00-namespace.yaml"
apiVersion: v1
kind: Namespace
metadata:
  name: eshop
```

```yaml title="10-config.yaml"
apiVersion: v1
kind: ConfigMap
metadata:
  name: eshop-config
  namespace: eshop
data:
  UseOnlyInMemoryDatabase: "true"
  ASPNETCORE_ENVIRONMENT: Development
```

### 6.2. Витрина

```yaml title="20-web.yaml"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: eshop
  labels:
    app: eshop
    component: web
spec:
  replicas: 2
  selector:
    matchLabels:
      app: eshop
      component: web
  template:
    metadata:
      labels:
        app: eshop
        component: web
    spec:
      containers:
        - name: web
          image: eshopweb:1.0
          ports:
            - containerPort: 8080
          envFrom:
            - configMapRef:
                name: eshop-config
          readinessProbe:
            tcpSocket: { port: 8080 }
            initialDelaySeconds: 5
            periodSeconds: 5
          resources:
            requests: { cpu: 100m, memory: 256Mi }
            limits: { cpu: "1", memory: 768Mi }
---
apiVersion: v1
kind: Service
metadata:
  name: web
  namespace: eshop
spec:
  type: NodePort
  selector:
    app: eshop
    component: web
  ports:
    - port: 80
      targetPort: 8080
      nodePort: 30106
```

### 6.3. Public API

Создайте `20-api.yaml` по образцу витрины. Отличия: имя и метка `component` — `api`, образ `eshoppublicapi:1.0`, одна реплика, `nodePort: 30200`.

??? note "Решение"
    ```yaml title="20-api.yaml"
    apiVersion: apps/v1
    kind: Deployment
    metadata:
      name: api
      namespace: eshop
      labels:
        app: eshop
        component: api
    spec:
      replicas: 1
      selector:
        matchLabels:
          app: eshop
          component: api
      template:
        metadata:
          labels:
            app: eshop
            component: api
        spec:
          containers:
            - name: api
              image: eshoppublicapi:1.0
              ports:
                - containerPort: 8080
              envFrom:
                - configMapRef:
                    name: eshop-config
              readinessProbe:
                tcpSocket: { port: 8080 }
                initialDelaySeconds: 5
                periodSeconds: 5
              resources:
                requests: { cpu: 100m, memory: 256Mi }
                limits: { cpu: "1", memory: 768Mi }
    ---
    apiVersion: v1
    kind: Service
    metadata:
      name: api
      namespace: eshop
    spec:
      type: NodePort
      selector:
        app: eshop
        component: api
      ports:
        - port: 80
          targetPort: 8080
          nodePort: 30200
    ```

### 6.4. Развёртывание

Примените всю папку. Файлы применяются в порядке имён, поэтому namespace создаётся первым:

```bash
kubectl apply -f .
kubectl -n eshop get all
kubectl -n eshop rollout status deploy/web
kubectl -n eshop logs deploy/api --tail=5
```

Проверьте с `workstation`:

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://$(minikube ip):30106/
curl -s -o /dev/null -w "%{http_code}\n" http://$(minikube ip):30200/swagger/index.html
```

Откройте в браузере (порты 5106 и 5200 открыты на стенде):

```bash
kubectl -n eshop port-forward --address 0.0.0.0 svc/web 5106:80 > /dev/null &
kubectl -n eshop port-forward --address 0.0.0.0 svc/api 5200:80 > /dev/null &
```

- `http://<IP workstation>:5106` — витрина;
- `http://<IP workstation>:5200/swagger` — Public API.

### 6.5. Масштабирование и наблюдение

```bash
kubectl -n eshop scale deploy/web --replicas=3
kubectl -n eshop get pods -o wide
kubectl -n eshop top pods
kubectl get events -n eshop --sort-by=.lastTimestamp | tail -10
```

!!! question "Подумайте"
    Корзина покупателя хранится в памяти пода (`UseOnlyInMemoryDatabase=true`). Что увидит покупатель, если следующий запрос попадёт на другую реплику? Какие варианты решения есть (внешняя БД, Redis для сессий, sticky sessions)?

!!! success "Проверка задания 6"
    `kubectl -n eshop get pods` показывает 3 пода `web` и 1 под `api` в статусе `Running`, оба `curl` возвращают `200`, витрина открывается в браузере.

---

## Задание 7. Очистка и самопроверка

```bash
pkill -f "kubectl.*port-forward"
kubectl delete -f ~/labs/lab2/service.yaml -f ~/labs/lab2/deployment-v2.yaml -f ~/labs/lab2/config.yaml
kubectl delete svc hello-internal
kubectl get all
```

!!! warning "Не удаляйте namespace eshop и кластер"
    Развёрнутый eShop понадобится в итоговой работе. Чтобы освободить ресурсы до следующего занятия, остановите кластер: `minikube stop` (данные сохранятся), а утром — `minikube start`.

### Контрольный список

- [ ] Могу объяснить роли control plane, узла, kubelet и kube-proxy
- [ ] Пишу манифесты Pod, Deployment и Service и применяю их через `kubectl apply`
- [ ] Понимаю связь Deployment → ReplicaSet → Pod и как работают метки и селекторы
- [ ] Знаю разницу между ClusterIP, NodePort и `port-forward`
- [ ] Выношу настройки в ConfigMap и Secret и понимаю, когда нужен перезапуск
- [ ] Настраиваю readiness/liveness-пробы и ресурсы
- [ ] Выполняю rolling update и откат через `kubectl rollout`
- [ ] Развернул eShopOnWeb в Kubernetes

## Дополнительные задания

1. **Автомасштабирование.** Создайте HPA для `hello`: `kubectl autoscale deployment hello --cpu=50% --min=2 --max=6`. Нагрузите сервис из временного пода (`kubectl run load --image=busybox --rm -it -- sh -c 'while true; do wget -qO- hello-internal > /dev/null; done'`) и наблюдайте `kubectl get hpa -w`.
2. **Ingress.** Включите `minikube addons enable ingress` и опишите Ingress, который публикует `/` на сервис `web`, а `/api` на сервис `api` в namespace `eshop`.
3. **Helm.** Создайте чарт `helm create eshop-chart`, вынесите образ, число реплик и порт в `values.yaml` и установите витрину командой `helm install`. Для сравнения посмотрите Helm-чарт eShopOnWeb в демо [AZD-AKS-Demo](https://github.com/maartenvandiemen/AZD-AKS-Demo) из галереи Trainer Demo Deploy.
4. **Namespace-квоты.** Создайте `ResourceQuota` для `eshop` (например, не больше 2 CPU и 3 ГБ памяти в limits) и проверьте, что `kubectl scale --replicas=6` упирается в квоту.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `ErrImagePull` / `ImagePullBackOff` для `hello` или `eshop*` | Образ не загружен в кластер: `minikube image load <образ>`; проверьте имя и тег |
| Под `Pending` | Не хватает ресурсов узла: `kubectl describe pod` → *Insufficient cpu/memory*. Уменьшите реплики или `requests` |
| `CrashLoopBackOff` | Процесс в контейнере завершается: `kubectl logs <под> --previous` |
| Под `Running`, но `READY 0/1` | Не проходит readiness-проба: проверьте путь и порт пробы (`kubectl describe pod`) |
| `The connection to the server ... was refused` | Кластер остановлен: `minikube status`, `minikube start` |
| `provided port is already allocated` | NodePort занят другим сервисом: `kubectl get svc -A | grep <порт>` |
| `port-forward` перестал работать | Под, к которому он был подключён, пересоздан: запустите `port-forward` заново |
