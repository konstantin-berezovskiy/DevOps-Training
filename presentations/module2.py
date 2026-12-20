"""Модуль 2. Kubernetes — слайды. Запуск:
python3 module2.py <шаблон AZ-401 .pptx> <выходной .pptx>
"""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "tools"))
from deck import Deck

d = Deck(sys.argv[1], "Модуль 2. Kubernetes")

d.title("Модуль 2. Оркестрация контейнеров с Kubernetes",
        "DevOps для инженеров. Базовый уровень",
        notes="Мостик от модуля 1: мы научились упаковывать приложение в образ и запускать его на одном хосте через Compose. "
              "Сегодня — как запускать те же образы на кластере: с самовосстановлением, масштабированием и обновлением без простоя.")

d.objectives("Цели модуля", "После изучения модуля вы сможете:", [
    "Объяснить, какие задачи решает оркестратор и как устроен кластер Kubernetes",
    "Работать с кластером через kubectl: императивно и декларативно",
    "Описывать Pod, Deployment, Service, ConfigMap и Secret в манифестах YAML",
    "Масштабировать приложение, выполнять rolling update и откат",
    "Развернуть eShopOnWeb в локальном кластере Minikube",
], notes="Каждая цель отрабатывается в ЛР 2. Kubernetes большой: в базовом курсе мы осваиваем ядро — "
         "объекты, без которых не обходится ни одно приложение.")

d.table("План модуля", "9 академических часов: 3 теории + 6 практики", ["Блок", "Содержание", "Время"], [
    ["1. Зачем оркестрация", "Ограничения одного хоста, задачи оркестратора", "20 мин"],
    ["2. Архитектура", "Control plane, узлы, etcd, kubelet; Minikube", "35 мин"],
    ["3. Объекты", "Pod, ReplicaSet, Deployment, метки и селекторы", "40 мин"],
    ["4. Сеть", "Service: ClusterIP, NodePort, LoadBalancer; Ingress", "25 мин"],
    ["5. Конфигурация", "ConfigMap, Secret, пробы, ресурсы, namespace", "25 мин"],
    ["6. Обновления и Azure", "Rolling update, откат, HPA; AKS и другие сервисы", "20 мин"],
    ["ЛР 2", "Minikube, hello и eShopOnWeb в Kubernetes", "6 ак. ч."],
], col_w=[2.8, 7.25, 2.0], notes="День 2 и первый час дня 3. Удобно чередовать: блоки 1–3, затем задания 0–2 ЛР; блоки 4–6, затем задания 3–6.")

# ---------------- Зачем ----------------
d.section("Зачем нужна оркестрация", "От одного хоста к кластеру")

d.cards("Чего не умеет Docker Compose", "Задачи, которые возникают в продакшене", [
    ("Отказ узла", "Хост упал — все контейнеры на нём недоступны, пока человек не поднимет их вручную"),
    ("Масштаб", "Нагрузка выросла — нужно больше экземпляров на нескольких машинах"),
    ("Обновление", "Новую версию надо выкатить без простоя и откатить при ошибке"),
    ("Размещение", "Кто решает, на каком сервере хватит CPU и памяти для контейнера?"),
], numbered=True, notes="Спросите группу, как они решают эти задачи сейчас: скрипты, ручной перезапуск, балансировщик. "
    "Оркестратор автоматизирует всё это на основе описания желаемого состояния.")

d.bullets("Kubernetes", "Платформа оркестрации контейнеров с открытым кодом", [
    "Создан в Google на опыте системы Borg, с 2014 года развивается в CNCF",
    "Декларативная модель: вы описываете желаемое состояние, кластер его поддерживает",
    "Цикл согласования: контроллеры постоянно сравнивают «как есть» и «как надо»",
    "Работает одинаково в облаке (AKS, EKS, GKE) и на своих серверах",
    "Стандартные образы OCI — те же, что мы собирали в модуле 1",
], visual=("stat", "Желаемое\n= фактическое", "Главный принцип: кластер сам приводит систему к описанию"),
   notes="Ключевая идея модуля — декларативность. Мы не говорим «запусти три контейнера», мы говорим «должно быть три реплики». "
         "Если одна упадёт, контроллер это заметит и создаст новую без участия человека.")

# ---------------- Архитектура ----------------
d.section("Архитектура Kubernetes", "Из чего состоит кластер")

d.stack("Компоненты кластера", "Control plane управляет, узлы выполняют",
        ("Control plane", [["kube-apiserver", "scheduler"], ["controller-manager", "cloud-controller"], "etcd — хранилище состояния"], [0, 1, 2]),
        ("Рабочий узел (node)", [["Pod", "Pod", "Pod"], ["kubelet", "kube-proxy"], "Среда выполнения (containerd)", "ОС узла (Linux)"], [0, 2, 1, 3]),
        notes="API-сервер — единственная точка входа, через него ходят и kubectl, и все компоненты. etcd хранит всё состояние кластера. "
              "Планировщик выбирает узел для пода, контроллеры поддерживают желаемое состояние. На узле kubelet запускает поды через containerd, "
              "kube-proxy настраивает сетевые правила для сервисов.")

d.process("Что происходит при kubectl apply", None, [
    ("kubectl", "Отправляет манифест в API-сервер"),
    ("API-сервер", "Проверяет и сохраняет объект в etcd"),
    ("Контроллер", "Deployment → ReplicaSet → объекты Pod"),
    ("Scheduler", "Назначает каждому поду узел"),
    ("kubelet", "Скачивает образ и запускает контейнеры"),
], caption="Каждый компонент следит за API-сервером и делает свою часть работы",
   notes="Подчеркните: компоненты не вызывают друг друга напрямую, они наблюдают за объектами через API. "
         "Поэтому система устойчива: если контроллер перезапустится, он просто продолжит согласование.")

d.cards("Где взять кластер", None, [
    ("Локально", ["Minikube — кластер в контейнере или VM", "kind, k3d, Docker Desktop", "Для обучения и разработки"]),
    ("Управляемый в облаке", ["Azure Kubernetes Service (AKS)", "Control plane обслуживает провайдер", "Платите за рабочие узлы"]),
    ("Свои серверы", ["kubeadm, k3s, Rancher, OpenShift", "Полный контроль и ответственность", "Обновления, etcd, сертификаты — на вас"]),
], notes="В ЛР используем Minikube с драйвером docker на рабочей VM: узел кластера — это контейнер. "
         "В конце модуля покажу, что те же манифесты работают в AKS.")

d.code("Minikube и kubectl", "Первые команды", """$ minikube start --driver=docker --cpus=2 --memory=6g
$ kubectl get nodes
NAME       STATUS   ROLES           AGE   VERSION
minikube   Ready    control-plane   40s   v1.37.0

$ kubectl cluster-info
$ kubectl get pods -A            # системные поды
$ kubectl api-resources          # типы объектов
$ kubectl explain deployment.spec

$ minikube image load hello:1.0  # образ с хоста в кластер
$ minikube addons enable metrics-server""", side=[
    "kubectl читает адрес кластера и ключи из ~/.kube/config",
    "Minikube не видит образы Docker хоста — их загружают командой image load",
    "kubectl explain — справка по полям манифестов",
], notes="Покажите вживую. Обратите внимание на контекст kubectl: kubectl config get-contexts. "
         "Работая с несколькими кластерами, важно понимать, к какому вы сейчас подключены.")

# ---------------- Объекты ----------------
d.section("Основные объекты", "Pod, ReplicaSet, Deployment")

d.bullets("Pod", "Наименьшая единица развёртывания", [
    "Один или несколько контейнеров с общими сетью и томами",
    "У пода свой IP-адрес внутри кластера",
    "Контейнеры пода всегда на одном узле",
    "Под смертен: при удалении или отказе узла он не возвращается сам",
    "Напрямую поды создают редко — ими управляют контроллеры",
], visual=("code", "apiVersion: v1\nkind: Pod\nmetadata:\n  name: hello-pod\n  labels:\n    app: hello\nspec:\n  containers:\n    - name: hello\n      image: hello:1.0\n      ports:\n        - containerPort: 5000"),
   notes="Аналогия: под — это «логический хост» для тесно связанных контейнеров, например приложение и sidecar-агент логов. "
         "В большинстве случаев в поде один контейнер. Покажите, что после kubectl delete pod он исчезает навсегда.")

d.two_col("Метки и селекторы", "Как объекты находят друг друга",
    ("Метки (labels)", ["Пары ключ-значение в metadata.labels", "app: hello, tier: web, env: prod", "Ставятся на любые объекты", "Не уникальны: одна метка у многих подов"]),
    ("Селекторы", ["Выбирают объекты по меткам", "Deployment управляет подами со своей меткой", "Service отправляет трафик подам по метке", "kubectl get pods -l app=hello"]),
    notes="Метки — клей Kubernetes. Именно по ним Deployment считает свои поды, а Service находит, куда слать трафик. "
          "Частая ошибка: метка в template не совпадает с selector — API-сервер такой Deployment не примет.")

d.code("Deployment", "Желаемое число реплик и шаблон пода", """apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
spec:
  replicas: 3                 # сколько подов должно быть
  selector:
    matchLabels:
      app: hello              # какие поды мои
  template:                   # шаблон нового пода
    metadata:
      labels:
        app: hello
    spec:
      containers:
        - name: hello
          image: hello:1.0
          ports:
            - containerPort: 5000""", side=[
    "Deployment создаёт ReplicaSet, ReplicaSet — поды",
    "Удалённый под сразу заменяется новым",
    "Изменение template — новая ревизия и rolling update",
    "kubectl scale меняет replicas",
], notes="Покажите цепочку kubectl get deploy,rs,pods. Удалите под и наблюдайте с -w, как появляется замена.")

d.table("Императивно и декларативно", None, ["", "Императивно", "Декларативно"], [
    ["Как", "kubectl run / create / scale / set image", "kubectl apply -f <файл или папка>"],
    ["Что описываем", "Действие: «сделай»", "Состояние: «должно быть так»"],
    ["Повторный запуск", "Ошибка или дубль", "Ничего не меняет, если состояние совпадает"],
    ["История и ревью", "Только в журнале терминала", "Манифесты в Git, ревью через pull request"],
    ["Где уместно", "Отладка, быстрые эксперименты", "Всё, что живёт дольше часа"],
], col_w=[2.6, 4.7, 4.75], notes="В ЛР используем оба стиля, но итоговое состояние всегда должно быть в манифестах. "
    "Это основа подхода GitOps (Argo CD, Flux) — упомяните одной фразой.")

# ---------------- Сеть ----------------
d.section("Сеть и доступ к приложению", "Service и Ingress")

d.cards("Типы Service", "Постоянный адрес для изменчивого набора подов", [
    ("ClusterIP", ["Внутренний IP и DNS-имя", "Доступ только внутри кластера", "Тип по умолчанию"]),
    ("NodePort", ["Порт 30000–32767 на каждом узле", "Доступ снаружи по IP узла", "Удобно для стендов"]),
    ("LoadBalancer", ["Внешний балансировщик облака", "В AKS — Azure Load Balancer", "Публичный IP для сервиса"]),
], notes="Поды пересоздаются с новыми IP, поэтому к ним обращаются через Service. Service балансирует трафик между подами по селектору. "
         "DNS-имя сервиса внутри кластера: <имя>.<namespace>.svc.cluster.local, внутри того же namespace достаточно <имя>.")

d.code("Service типа NodePort", None, """apiVersion: v1
kind: Service
metadata:
  name: hello
spec:
  type: NodePort
  selector:
    app: hello          # поды с этой меткой
  ports:
    - port: 80          # порт сервиса
      targetPort: 5000  # порт контейнера
      nodePort: 30080   # порт на узле

$ curl http://$(minikube ip):30080/health
$ kubectl port-forward --address 0.0.0.0 svc/hello 8080:80""", side=[
    "Три порта: сервиса, контейнера и узла",
    "kubectl get endpointslices — какие поды за сервисом",
    "port-forward — туннель к одному поду для отладки",
    "Ingress — HTTP-маршрутизация по имени и пути (доп. задание)",
], notes="Самая частая путаница — port, targetPort и nodePort. Нарисуйте путь запроса: узел:30080 → сервис:80 → под:5000.")

# ---------------- Конфигурация ----------------
d.section("Конфигурация и надёжность", "ConfigMap, Secret, пробы, ресурсы")

d.two_col("ConfigMap и Secret", "Настройки отдельно от образа",
    ("ConfigMap", ["Несекретные параметры: флаги, URL, файлы конфигурации", "В под — как переменные (envFrom) или файлы (том)", "Один образ — разные окружения", "Изменение env требует перезапуска подов"]),
    ("Secret", ["Пароли, токены, ключи, сертификаты", "Хранится в base64 — это не шифрование!", "Доступ ограничивают через RBAC", "В продакшене: шифрование etcd, Key Vault"]),
    notes="Это принцип 12-factor app: конфигурация в окружении. Для eShop мы выносим UseOnlyInMemoryDatabase и ASPNETCORE_ENVIRONMENT в ConfigMap. "
          "Покажите base64 -d на секрете, чтобы убедить группу, что Secret сам по себе не защищает данные.")

d.code("Пробы и ресурсы", "Чтобы Kubernetes понимал состояние приложения", """containers:
  - name: hello
    image: hello:1.0
    readinessProbe:          # готов ли принимать трафик
      httpGet: { path: /health, port: 5000 }
      periodSeconds: 5
    livenessProbe:           # жив ли процесс (иначе — рестарт)
      httpGet: { path: /health, port: 5000 }
      initialDelaySeconds: 10
    resources:
      requests: { cpu: 50m, memory: 64Mi }   # для планировщика
      limits:   { cpu: 250m, memory: 128Mi } # потолок""", side=[
    "readiness: под не получает трафик, пока не готов",
    "liveness: зависший контейнер перезапускается",
    "requests: планировщик ищет узел с запасом",
    "limits: превышение памяти — OOMKilled",
], notes="Без readiness-пробы rolling update отправит трафик в под, который ещё стартует, и пользователи увидят ошибки. "
         "50m — это 0,05 ядра. Покажите kubectl describe node: Allocated resources.")

d.bullets("Пространства имён (namespace)", "Логическое разделение кластера", [
    "Изолируют имена объектов: web в eshop и web в test — разные объекты",
    "Границы для прав доступа (RBAC) и квот (ResourceQuota)",
    "Системные компоненты живут в kube-system",
    "kubectl -n eshop get all; kubectl get pods -A",
    "В ЛР eShopOnWeb разворачивается в namespace eshop",
], visual=("code", "apiVersion: v1\nkind: Namespace\nmetadata:\n  name: eshop\n---\n$ kubectl apply -f eshop/\n$ kubectl -n eshop get all"),
   notes="Namespace — не граница безопасности сам по себе, а основа для неё. Сетевую изоляцию дают NetworkPolicy.")

# ---------------- Обновления ----------------
d.section("Обновление и масштабирование", "Rolling update, откат, автомасштабирование")

d.process("Rolling update", "maxSurge: 1, maxUnavailable: 0", [
    ("Новый ReplicaSet", "Создаётся под версии 2.0"),
    ("Readiness", "Ждём, пока проба пройдёт"),
    ("Трафик", "Service начинает слать запросы в новый под"),
    ("Старый под", "Один под версии 1.0 удаляется"),
    ("Повтор", "Пока все поды не станут 2.0"),
], caption="Старый ReplicaSet остаётся с 0 реплик — это и есть точка отката",
   notes="В ЛР слушатели запускают цикл curl и видят, что во время обновления нет ни одной ошибки. "
         "Затем выкатывают несуществующий образ hello:3.0: новый под висит в ImagePullBackOff, а старые продолжают работать.")

d.code("Управление выкаткой", None, """$ kubectl set image deployment/hello hello=hello:2.0
$ kubectl annotate deployment/hello \\
    kubernetes.io/change-cause="Версия 2.0"
$ kubectl rollout status deployment/hello
$ kubectl rollout history deployment/hello
REVISION  CHANGE-CAUSE
1         <none>
2         Версия 2.0

$ kubectl rollout undo deployment/hello           # к предыдущей
$ kubectl rollout undo deployment/hello --to-revision=1
$ kubectl rollout restart deployment/hello        # перечитать ConfigMap""", side=[
    "Каждое изменение шаблона пода — новая ревизия",
    "change-cause — подпись ревизии в истории",
    "undo возвращает предыдущий шаблон пода",
    "В Git-подходе откат — это revert коммита",
], notes="Подчеркните, что undo откатывает только шаблон пода, а не ConfigMap. Поэтому настройки и образы версионируют вместе.")

d.cards("Масштабирование", None, [
    ("Вручную", ["kubectl scale --replicas=5", "или replicas в манифесте", "Мгновенно, но под контролем человека"]),
    ("HPA", ["HorizontalPodAutoscaler", "По CPU/памяти из metrics-server", "kubectl autoscale --cpu=50% --min=2 --max=6"]),
    ("Узлы кластера", ["Cluster Autoscaler в AKS", "Добавляет VM, когда подам не хватает места", "Работает вместе с HPA"]),
], notes="HPA — дополнительное задание ЛР. Для работы HPA у контейнеров должны быть requests: проценты считаются от них.")

d.table("Kubernetes и контейнеры в Azure", "Где запускать образы из модуля 1", ["Сервис", "Когда выбирать", "Kubernetes виден?"], [
    ["Azure Container Instances", "Один контейнер или задача по запросу", "Нет"],
    ["Azure Container Apps", "Микросервисы и API без управления кластером", "Нет (внутри — Kubernetes)"],
    ["App Service for Containers", "Веб-приложение с привычной моделью App Service", "Нет"],
    ["Azure Kubernetes Service", "Полный контроль, много сервисов, свои операторы", "Да, те же манифесты"],
], col_w=[3.6, 5.6, 2.85], notes="По мотивам демо Azure Container Hosting Comparison из галереи Trainer Demo Deploy. "
    "Демонстрация преподавателя: тот же Deployment eShop в AKS (демо AZD-AKS-Demo содержит Helm-чарт eShopOnWeb). "
    "Чем выше уровень абстракции, тем меньше нужно знать о Kubernetes, но меньше и гибкости.")

d.code("eShopOnWeb в Kubernetes", "ЛР 2, задание 6", """eshop/
├── 00-namespace.yaml   # namespace eshop
├── 10-config.yaml      # ConfigMap: UseOnlyInMemoryDatabase=true
├── 20-web.yaml         # Deployment (2 реплики) + Service :30106
└── 20-api.yaml         # Deployment (1 реплика) + Service :30200

$ minikube image load eshopweb:1.0 eshoppublicapi:1.0
$ kubectl apply -f eshop/
$ kubectl -n eshop get all
$ kubectl -n eshop scale deploy/web --replicas=3""", side=[
    "Те же образы и переменные, что в compose.lab.yaml",
    "Файлы применяются по порядку имён",
    "Корзина в памяти пода: подумайте про реплики",
    "Пригодится в итоговой работе",
], notes="Сравните с compose.lab.yaml из ЛР 1: services → Deployment + Service, environment → ConfigMap, ports → Service. "
         "Вопрос группе: что будет с корзиной при трёх репликах? Ответ: запросы попадают на разные поды, корзина «теряется» — нужна внешняя БД или Redis.")

# ---------------- ЛР и итоги ----------------
d.section("Лабораторная работа 2", "Развёртывание приложений в Kubernetes")

d.process("ЛР 2: что предстоит сделать", "6 академических часов, стенд: workstation + Minikube", [
    ("Кластер", "Minikube, образы hello и eShop"),
    ("Pod и Deployment", "Манифесты, замена подов, scale"),
    ("Service", "ClusterIP, NodePort, port-forward"),
    ("Настройки", "ConfigMap, Secret, пробы, ресурсы"),
    ("Выкатка", "Rolling update, ошибка, откат; eShop"),
], caption="Описание и проверочные шаги — на сайте лабораторных работ и в PDF",
   notes="Перед ЛР проверьте, что у всех запустился minikube и загружены образы: это самый долгий шаг. "
         "Если образов eShop нет после ЛР 1, начните их сборку сразу, параллельно с заданием 1.")

d.quiz("Проверка знаний (1/3)", "Какой компонент выбирает узел для нового пода?", [
    "kubelet",
    "kube-scheduler",
    "etcd",
    "kube-proxy",
], notes="Правильный ответ: Б. kubelet только запускает под на уже назначенном узле.")

d.quiz("Проверка знаний (2/3)", "Под Deployment удалили командой kubectl delete pod. Что произойдёт?", [
    "Deployment перейдёт в статус Failed",
    "Ничего: реплик станет меньше",
    "ReplicaSet создаст новый под взамен",
    "Удалится весь Deployment",
], notes="Правильный ответ: В. Контроллер ReplicaSet восстанавливает желаемое число реплик.")

d.quiz("Проверка знаний (3/3)", "Какой тип Service открывает порт 30000–32767 на каждом узле кластера?", [
    "ClusterIP",
    "LoadBalancer",
    "ExternalName",
    "NodePort",
], notes="Правильный ответ: Г.")

d.cards("Итоги модуля", None, [
    ("Архитектура", "Control plane и узлы, декларативная модель и цикл согласования"),
    ("Объекты", "Pod, Deployment, Service, ConfigMap, Secret, namespace"),
    ("Надёжность", "Пробы, ресурсы, масштабирование, rolling update и откат"),
    ("Дальше", "Модуль 3: настраиваем серверы с Ansible"),
], numbered=True, notes="Не удаляйте namespace eshop: в итоговой работе он понадобится. На ночь можно выполнить minikube stop.")

d.save(sys.argv[2])
print("slides:", d.n)
