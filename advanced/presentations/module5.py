"""Модуль 5. Kubernetes и экосистема — слайды. Запуск:
python module5.py <шаблон AZ-401 .pptx> <выходной .pptx>
"""
from _common import new_deck, save

d = new_deck("Модуль 5. Kubernetes")

d.title("Модуль 5. Kubernetes и экосистема",
        "Docker, kubeadm, Kustomize, Helm, Istio",
        notes="Перед модулем остановите ELK и мониторинг на рабочих VM: Minikube с Istio занимает до 8 ГБ.")

d.objectives("Цели модуля", "После изучения модуля вы сможете:", [
    "Описать архитектуру Kubernetes и роль Docker и containerd",
    "Развернуть кластер kubeadm из двух узлов",
    "Управлять приложением манифестами: Deployment, Service, ConfigMap, пробы, ресурсы",
    "Готовить окружения с Kustomize и пакеты с Helm",
    "Управлять трафиком и безопасностью сервисов с Istio",
])

d.table("План модуля", "8 академических часов: 3 теории + 5 практики", ["Блок", "Содержание", "Время"], [
    ["1. Архитектура", "Плоскость управления, узлы, CRI, CNI; Docker и containerd", "30 мин"],
    ["2. Объекты и эксплуатация", "Deployment, Service, ConfigMap, пробы, ресурсы, HPA", "35 мин"],
    ["3. Kustomize и Helm", "Базы и overlay, чарты, шаблоны, выпуски, OCI", "45 мин"],
    ["4. Istio", "Сеть сервисов, Gateway, VirtualService, отказы, mTLS", "25 мин"],
    ["ЛР 5", "Кластер kubeadm и «Каталог» в Minikube с Kustomize, Helm и Istio", "5 ак. ч."],
], col_w=[3.3, 6.75, 2.0])

d.section("Архитектура Kubernetes", None)

d.stack("Кластер Kubernetes", "В ЛР 5: node1 — control plane, node2 — рабочий узел",
    ("Плоскость управления", ["kube-apiserver", ["etcd", "scheduler"], "controller-manager", "kubelet + containerd"], [0, 1, 2, 3]),
    ("Рабочий узел", [["Pod", "Pod", "Pod"], "kube-proxy", "CNI: Flannel, Calico, Cilium", "kubelet + containerd"], [0, 1, 2, 3]),
    notes="Все компоненты общаются только через API-сервер. etcd — единственное хранилище состояния кластера: его резервное копирование обязательно.")

d.two_col("Docker и Kubernetes", "Кто что делает",
    ("Docker", ["Сборка образов (Dockerfile, BuildKit)", "Локальный запуск и Compose", "Реестры и формат образа OCI", "В CI собирает образы"]),
    ("Kubernetes", ["Запускает образы через CRI: containerd, CRI-O", "Docker Engine на узлах не нужен (dockershim удалён в 1.24)", "Образ Docker = образ OCI — работает везде", "Планирование, самовосстановление, масштабирование"]),
    notes="В ЛР 5 Minikube работает с runtime containerd: поэтому образ либо собирается командой minikube image build, либо загружается minikube image load.")

d.process("kubeadm: создание кластера", None, [
    ("Подготовка", "swap off, модули ядра, sysctl, containerd"),
    ("Пакеты", "kubeadm, kubelet, kubectl, apt-mark hold"),
    ("init", "kubeadm init --config на node1"),
    ("CNI", "Flannel: сеть подов 10.244.0.0/16"),
    ("join", "kubeadm join на node2 по токену"),
], caption="Подготовку узлов делает плейбук Ansible prepare.yml — модуль 2 в действии",
   notes="Управляемые кластеры (AKS, EKS, GKE) прячут плоскость управления, но знать kubeadm полезно для своих площадок и экзамена CKA.")

d.section("Объекты и эксплуатация", None)

d.code("Deployment с пробами и ресурсами", None, """apiVersion: apps/v1
kind: Deployment
metadata: { name: catalog }
spec:
  replicas: 2
  selector: { matchLabels: { app: catalog } }
  template:
    metadata: { labels: { app: catalog } }
    spec:
      securityContext: { runAsNonRoot: true }
      containers:
        - name: catalog
          image: catalog:1.0
          ports: [{ name: http, containerPort: 8000 }]
          envFrom: [{ configMapRef: { name: catalog-config } }]
          readinessProbe: { httpGet: { path: /health, port: http } }
          livenessProbe:  { httpGet: { path: /health, port: http } }
          resources:
            requests: { cpu: 50m, memory: 64Mi }
            limits:   { memory: 256Mi }""", side=[
    "readiness — принимать ли трафик",
    "liveness — перезапускать ли контейнер",
    "requests — для планировщика, limits — потолок",
    "runAsNonRoot — образ с USER 65534",
])

d.table("Эксплуатация приложения", None, ["Задача", "Команда"], [
    ["Обновить образ", "kubectl set image deploy/catalog catalog=catalog:1.1"],
    ["Следить за выкаткой", "kubectl rollout status deploy/catalog"],
    ["Откатить", "kubectl rollout undo deploy/catalog"],
    ["Масштабировать", "kubectl scale deploy/catalog --replicas=3, HPA по CPU"],
    ["Разобраться", "kubectl describe pod, kubectl logs -f, kubectl get events"],
    ["Сравнить с кодом", "kubectl diff -f / -k"],
], col_w=[3.3, 8.75])

d.section("Kustomize и Helm", "Окружения и пакеты")

d.two_col("Kustomize и Helm", "Два подхода к конфигурации",
    ("Kustomize", ["Чистый YAML без шаблонов", "base + overlays (dev, prod)", "Патчи: strategic merge, JSON 6902", "Генераторы ConfigMap и Secret с хешем", "Встроен: kubectl apply -k"]),
    ("Helm", ["Шаблоны Go + values.yaml", "Чарт — пакет с версией", "Выпуски: install, upgrade, rollback, history", "Зависимости, хуки, тесты", "Реестры: OCI, Artifact Hub"]),
    notes="Часто сочетают: сторонние компоненты ставят Helm, своё приложение — Kustomize, или Helm с постобработкой Kustomize.")

d.code("Kustomize: overlay prod", None, """# overlays/prod/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: catalog-prod
resources: [../../base, hpa.yaml]
images:
  - name: catalog
    newTag: "1.1"
patches:
  - path: deployment-patch.yaml        # replicas: 3, ресурсы
  - target: { kind: Deployment, name: catalog }
    patch: |-
      - op: replace
        path: /spec/template/spec/containers/0/livenessProbe/periodSeconds
        value: 5
configMapGenerator:
  - name: catalog-config
    behavior: merge
    literals: [APP_ENV=prod]""", side=[
    "base не меняется",
    "Смена ConfigMap → новый хеш в имени → перезапуск подов",
    "kustomize build overlays/prod — посмотреть итог",
])

d.code("Helm: чарт", None, """catalog/
  Chart.yaml          # name, version 0.1.0, appVersion 1.0
  values.yaml         # replicaCount, image, app.color, hpa
  values-prod.yaml
  templates/
    _helpers.tpl
    deployment.yaml   # {{ .Values.replicaCount }}
    service.yaml
    configmap.yaml
    hpa.yaml          # {{- if .Values.hpa.enabled }}
    NOTES.txt
    tests/test-health.yaml

helm lint ./catalog
helm upgrade --install shop ./catalog -n shop --create-namespace
helm upgrade shop ./catalog --set app.color=red
helm rollback shop 1
helm test shop""", side=[
    "Helm 4: OCI по умолчанию, server-side apply",
    "Аннотация checksum/config — перезапуск при смене ConfigMap",
    "helm template — отладка без кластера",
    "helm history — журнал выпусков",
])

d.section("Istio", "Сеть сервисов")

d.stack("Istio", "Управление трафиком без изменения кода",
    ("Плоскость управления", ["istiod: конфигурация, сертификаты", "Gateway, VirtualService, DestinationRule", "PeerAuthentication, AuthorizationPolicy"], [0, 1, 2]),
    ("Плоскость данных", ["istio-ingressgateway", ["Pod + Envoy", "Pod + Envoy"], "mTLS между прокси"], [3, 1, 2]),
    notes="Sidecar внедряется при создании пода в пространстве с меткой istio-injection=enabled. Новый режим ambient работает без sidecar (ztunnel).")

d.code("Канареечный выпуск", None, """apiVersion: networking.istio.io/v1
kind: VirtualService
metadata: { name: catalog }
spec:
  hosts: ["*"]
  gateways: [catalog-gateway]
  http:
    - match:
        - headers: { x-canary: { exact: "true" } }
      route:
        - destination: { host: catalog, subset: v2 }
    - route:
        - destination: { host: catalog, subset: v1 }
          weight: 80
        - destination: { host: catalog, subset: v2 }
          weight: 20""", side=[
    "subset v1/v2 — по меткам version в DestinationRule",
    "Тестировщики идут на v2 по заголовку",
    "Постепенно 80/20 → 50/50 → 0/100",
    "Метрики Istio — в Prometheus и Kiali",
])

d.table("Канарейка при еженедельных выпусках", "Пример недели: v2 приходит на смену v1", ["День", "Трафик на v2", "Что делаем"], [
    ["Понедельник", "0 %", "Выкладываем v2 рядом с v1, проверяют тестировщики по заголовку"],
    ["Вторник", "5 %", "Сравниваем ошибки и задержку v1 и v2"],
    ["Среда", "25 %", "Добавляем бизнес-метрики: заказы, оплаты"],
    ["Четверг", "50 % → 100 %", "v2 становится основной, v1 держим для отката"],
    ["Пятница", "100 %", "Наблюдаем и убираем v1; для v3 «старой» будет v2"],
], col_w=[2.3, 2.3, 7.45])

d.cards("Правила канареечного выпуска", "Чтобы выпускать новую версию каждую неделю", [
    ("Критерии заранее", "Например: 5xx не больше 1 %, p95 не хуже v1 более чем на 10 %"),
    ("Одна за раз", "Не начинаем v3, пока v2 не принята или не откачена"),
    ("Совместимая база", "Схема подходит обеим версиям; старый столбец удаляем позже"),
    ("Достаточно трафика", "5 % от 100 запросов в час — всего 5 запросов: выводы делать рано"),
    ("Закрепление", "Пользователь остаётся на одной версии, корзина не «прыгает»"),
    ("Автоматизация", "Argo Rollouts или Flagger меняют веса и откатывают по метрикам"),
])

d.table("Канареечный выпуск: типичные примеры", None, ["Где", "Кто получает первым", "На что смотреть"], [
    ["Интернет-магазин", "5 % покупателей", "Ошибок нет, но оплат меньше — откат"],
    ["API для партнёров", "Внутренние клиенты, затем один партнёр", "Ошибки 4xx/5xx, совместимость формата"],
    ["Мобильное приложение", "Малая доля в магазине приложений", "Сбои; установленное не откатить — флаги функций"],
    ["Несколько регионов", "Самый малонагруженный регион", "Сутки без отклонений — следующий регион"],
], col_w=[3.0, 4.3, 4.75])

d.table("Ещё возможности Istio", None, ["Возможность", "Ресурс"], [
    ["Таймауты и повторы", "VirtualService: timeout, retries"],
    ["Внесение отказов (chaos)", "VirtualService: fault.delay, fault.abort"],
    ["Ограничение соединений, circuit breaker", "DestinationRule: trafficPolicy, outlierDetection"],
    ["Шифрование и проверка подлинности", "PeerAuthentication: mTLS STRICT"],
    ["Кто к кому может обращаться", "AuthorizationPolicy"],
    ["Наблюдаемость", "Метрики Envoy, трассировки, Kiali"],
], col_w=[5.3, 6.75])

d.process("ЛР 5: что предстоит сделать", "5 академических часов", [
    ("kubeadm", "Кластер node1 + node2"),
    ("Манифесты", "«Каталог» в Minikube"),
    ("Kustomize", "dev и prod"),
    ("Helm", "Чарт, выпуски, откат"),
    ("Istio", "Канарейка, отказы, mTLS"),
], caption="Minikube профиля adv: minikube start -p adv --cpus=4 --memory=8g")

d.quiz("Проверка знаний (1/3)", "Какая проба решает, направлять ли на под трафик Service?", [
    "livenessProbe",
    "readinessProbe",
    "startupProbe",
    "Никакая, трафик идёт всегда",
], notes="Правильный ответ: Б.")

d.quiz("Проверка знаний (2/3)", "Чем Kustomize отличается от Helm?", [
    "Kustomize накладывает патчи на обычный YAML, Helm рендерит шаблоны из values",
    "Kustomize работает только в облаке",
    "Helm не умеет откатывать выпуски",
    "Kustomize требует отдельный сервер в кластере",
], notes="Правильный ответ: А.")

d.quiz("Проверка знаний (3/3)", "Что делает PeerAuthentication с режимом STRICT?", [
    "Включает HTTPS на входном шлюзе",
    "Принимает только трафик mTLS от прокси сети сервисов",
    "Ограничивает число запросов",
    "Запрещает DNS внутри кластера",
], notes="Правильный ответ: Б.")

d.cards("Итоги модуля и курса", None, [
    ("Kubernetes", "Архитектура, kubeadm, объекты, эксплуатация"),
    ("Конфигурация", "Kustomize для окружений, Helm для пакетов"),
    ("Istio", "Маршрутизация, отказы, mTLS"),
    ("Курс", "Git → IaC → CI/CD → мониторинг → Kubernetes"),
], numbered=True, notes="Подведите итоги недели. Напомните: стенды останавливаются после курса, сохраните свои репозитории (git bundle или push на GitHub).")

save(d)
