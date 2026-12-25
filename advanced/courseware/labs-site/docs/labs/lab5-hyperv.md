# ЛР 5 (Hyper-V). Kubernetes: кластер kubeadm, манифесты, Kustomize, Helm и Istio

**Время:** 5 академических часов · **Стенд:** локальные VM Hyper-V: `node1`, `node2` (кластер kubeadm), `workstation` (Minikube, kubectl, Helm, Kustomize, istioctl) · **Модуль:** 5. Kubernetes и DevOps

!!! info "Локальный стенд"
    Вариант [ЛР 5](lab5.md) для VM Hyper-V на серверах 214 и 223: `workstation` (192.168.56.10), `node1` (.11), `node2` (.12). Azure не нужен. Подключение, адреса и память — на странице [Локальный стенд Hyper-V](../stand-hyperv.md).

## Цели

После выполнения работы вы сможете:

- установить кластер Kubernetes из двух узлов с помощью kubeadm и подключить к нему kubectl;
- собрать образ приложения и развернуть его манифестами: Deployment с пробами и ресурсами, Service, ConfigMap;
- управлять конфигурацией окружений с Kustomize: base и overlays, генераторы, патчи;
- написать Helm-чарт, устанавливать, обновлять и откатывать релизы, ставить чарты из OCI-реестра;
- установить Istio, включить sidecar, разделить трафик между версиями (canary), внести отказы и включить mTLS.

## Схема работы

```text
 workstation: kubectl ── контексты ──┬─► lab (kubeadm): node1 (control plane) + node2 (worker), CNI Flannel
                                     └─► adv (Minikube, 4 vCPU / 7 ГБ)
                                           ├─ ns catalog        — манифесты (задание 2)
                                           ├─ ns catalog-dev/prod — Kustomize (задание 3)
                                           ├─ ns shop           — Helm (задание 4)
                                           └─ ns catalog-mesh   — Istio: v1 / v2, Gateway, VirtualService (задание 5)
```

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка | 10 мин |
| 1 | Кластер kubeadm на node1 и node2 | 55 мин |
| 2 | Образ и манифесты в Minikube | 35 мин |
| 3 | Kustomize: окружения dev и prod | 35 мин |
| 4 | Helm: свой чарт и готовые чарты | 45 мин |
| 5 | Istio: canary, отказы, mTLS | 45 мин |
| 6 | Очистка | 5 мин |

Файлы — `~/course/advanced/labs/lab5`.

---

## Задание 0. Подготовка

Остановите то, что занимает память, — GitLab, мониторинг и ELK:

```bash
for d in lab3/gitlab lab4/monitoring lab4/elk; do (cd ~/advanced/$d 2>/dev/null && docker compose stop); done
free -h
mkdir -p ~/advanced && cp -r ~/course/advanced/labs/lab5 ~/advanced/ && cd ~/advanced/lab5 && tree
kubectl version --client; helm version --short; kustomize version; istioctl version --remote=false
```

!!! warning "Узлы node1 и node2"
    Задание 1 превращает узлы в кластер Kubernetes. Контейнеры Docker из ЛР 3 продолжают работать рядом (оба используют containerd), но развёртывание ЛР 3 на узлы после этого лучше не повторять.

---

## Задание 1. Кластер kubeadm на node1 и node2

### 1.0. Второй процессор для узлов

kubeadm требует для control plane не меньше 2 vCPU, а у локальных узлов по умолчанию 1. Проверьте с рабочей VM:

```bash
ssh node1 nproc; ssh node2 nproc
```

Если выводится `1`, на **сервере** 214 / 223 откройте PowerShell **от имени администратора** (узлы перезагрузятся, это около минуты):

```powershell
Stop-VM devops-node1, devops-node2
Set-VMProcessor devops-node1, devops-node2 -Count 2
Start-VM devops-node1, devops-node2
```

Рабочую VM выключать не нужно. Повторите проверку: оба узла выводят `2`.

### 1.1. Подготовка узлов

Kubernetes требует от каждого узла: модули ядра `overlay` и `br_netfilter`, пересылку пакетов, выключенный своп, среду выполнения контейнеров (containerd) с драйвером cgroup `systemd` и пакеты `kubeadm`, `kubelet`, `kubectl` одной версии.

```bash
cd ~/advanced/lab5/cluster
cat prepare.yml
ansible-playbook -i ~/labs/lab3/inventory.ini prepare.yml
ansible all -i ~/labs/lab3/inventory.ini -a "kubeadm version -o short"
```

### 1.2. Плоскость управления на node1

```bash
cat kubeadm-config.yaml
scp kubeadm-config.yaml node1:
ssh node1
```

Дальше — на **node1**:

```bash
sudo kubeadm init --config kubeadm-config.yaml        # 1-2 минуты
mkdir -p ~/.kube && sudo cp /etc/kubernetes/admin.conf ~/.kube/config && sudo chown $(id -u):$(id -g) ~/.kube/config
kubectl get nodes                                      # NotReady: нет сетевого плагина
kubectl get pods -n kube-system                        # coredns в Pending
sudo ls /etc/kubernetes/manifests                      # статические поды: apiserver, etcd, scheduler, controller-manager
```

Установите сетевой плагин (CNI) Flannel — он даёт подам адреса из `podSubnet` и связывает узлы оверлейной сетью VXLAN:

```bash
kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
kubectl get pods -A -w                                 # Ctrl+C, когда coredns станет Running
kubectl get nodes
sudo kubeadm token create --print-join-command        # команда присоединения узла — скопируйте её
exit
```

### 1.3. Рабочий узел node2

```bash
ssh node2 sudo <команда kubeadm join ... из предыдущего шага>
```

### 1.4. kubectl на рабочей VM

```bash
scp node1:.kube/config ~/.kube/lab-cluster.yaml
sed -i 's#https://node1:6443#https://192.168.56.11:6443#' ~/.kube/lab-cluster.yaml
export KUBECONFIG=~/.kube/config:~/.kube/lab-cluster.yaml
kubectl config get-contexts
kubectl config use-context kubernetes-admin@lab
kubectl get nodes -o wide
kubectl create deployment web --image=nginx:alpine --replicas=3
kubectl get pods -o wide                               # поды на node2: на control plane стоит taint
kubectl describe node node1 | grep -i taint
```

Чтобы `KUBECONFIG` сохранялся, добавьте `export` в `~/.bashrc`.

!!! success "Проверка задания 1"
    `kubectl get nodes` показывает `node1` (control-plane) и `node2` в состоянии `Ready`, версия v1.38; поды `web` — `Running`.

---

## Задание 2. Образ и манифесты в Minikube

Для остальных заданий нужен кластер просторнее — Minikube с отдельным профилем `adv` (кластер базового курса не затрагивается):

```bash
minikube start -p adv --cpus=4 --memory=7g            # 2-3 минуты
minikube -p adv addons enable metrics-server          # метрики для HPA в задании 3
kubectl config get-contexts                            # текущий контекст — adv
minikube -p adv image build -t catalog:1.0 ~/course/advanced/labs/app
minikube -p adv image ls | grep catalog
```

`minikube image build` собирает образ прямо в среде выполнения узла Minikube (containerd), поэтому реестр не нужен (`imagePullPolicy: IfNotPresent`).

```bash
cd ~/advanced/lab5/manifests
cat catalog.yaml
kubectl apply -f catalog.yaml
kubectl -n catalog rollout status deploy/catalog
kubectl -n catalog get all
kubectl -n catalog port-forward svc/catalog 8080:80 &
curl -s localhost:8080/health; echo
```

Проверьте поведение проб и ресурсов:

```bash
kubectl -n catalog describe pod -l app=catalog | grep -A3 -E "Liveness|Readiness|Limits"
kubectl -n catalog set env deploy/catalog APP_COLOR=orange         # rolling update
kubectl -n catalog rollout history deploy/catalog
kubectl -n catalog rollout undo deploy/catalog
kubectl -n catalog scale deploy/catalog --replicas=4 && kubectl -n catalog get pods
kill %1
```

!!! success "Проверка задания 2"
    `curl localhost:8080/health` возвращает `"env":"minikube"`; после `rollout undo` в истории две ревизии, 2 и 3: откат не создаёт копию, а переносит ревизию 1 в конец списка под номером 3.

---

## Задание 3. Kustomize: окружения dev и prod

Kustomize накладывает изменения (overlays) на общую базу (base) без шаблонов — результат остаётся обычным YAML. Он встроен в kubectl (`kubectl apply -k`).

```bash
cd ~/advanced/lab5/kustomize
tree
cat base/kustomization.yaml overlays/prod/kustomization.yaml
kustomize build overlays/dev | less
diff <(kustomize build overlays/dev) <(kustomize build overlays/prod)
```

Обратите внимание:

- `configMapGenerator` добавляет к имени ConfigMap хеш содержимого (`catalog-config-5h7k...`): изменение настроек меняет имя и автоматически перезапускает поды;
- `namePrefix`, `namespace`, `labels` применяются ко всем ресурсам overlay;
- в prod — стратегический merge-патч (`deployment-patch.yaml`) и JSON-патч, HPA и образ с тегом `1.1`.

```bash
# «новая версия» для prod: собираем в Docker рабочей VM и загружаем в Minikube
docker build -t catalog:1.1 --build-arg APP_VERSION=1.1 ~/course/advanced/labs/app
minikube -p adv image load catalog:1.1
minikube -p adv image ls | grep catalog
kubectl apply -k overlays/dev
kubectl apply -k overlays/prod
kubectl get deploy,hpa -n catalog-dev; kubectl get deploy,hpa -n catalog-prod
kubectl -n catalog-prod get deploy catalog -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

Измените цвет prod в `overlays/prod/kustomization.yaml` (`APP_COLOR=#6a1b9a`) и посмотрите, что изменится, до применения:

```bash
kubectl diff -k overlays/prod
kubectl apply -k overlays/prod && kubectl -n catalog-prod get cm
```

!!! success "Проверка задания 3"
    В `catalog-dev` работает `dev-catalog` (1 реплика), в `catalog-prod` — `catalog` (3 реплики, образ `catalog:1.1`, HPA); после смены цвета появился ConfigMap с новым хешем.

---

## Задание 4. Helm: свой чарт и готовые чарты

### 4.1. Чарт «Каталога»

```bash
cd ~/advanced/lab5/helm
tree catalog
cat catalog/Chart.yaml catalog/values.yaml
cat catalog/templates/deployment.yaml
helm lint catalog
helm template shop catalog | less                      # результат шаблонизации без установки
helm template shop catalog -f catalog/values-prod.yaml | grep -A3 "kind: HorizontalPodAutoscaler"
```

Сравните с `helm create demo` — так выглядит заготовка нового чарта.

### 4.2. Релиз: установка, обновление, откат

```bash
helm install shop catalog -n shop --create-namespace --wait
helm list -n shop
kubectl -n shop get all
helm upgrade shop catalog -n shop --set app.color=red --set replicaCount=3 --wait
helm history shop -n shop
helm get values shop -n shop
helm rollback shop 1 -n shop --wait
helm history shop -n shop
helm test shop -n shop
```

Аннотация `checksum/config` в шаблоне Deployment перезапускает поды при изменении ConfigMap — без неё новые настройки не применились бы.

### 4.3. Готовые чарты

Чарты публикуются в HTTP-репозиториях и OCI-реестрах. Установите демонстрационное приложение podinfo из OCI-реестра GitHub:

```bash
helm show values oci://ghcr.io/stefanprodan/charts/podinfo | head -30
helm install podinfo oci://ghcr.io/stefanprodan/charts/podinfo -n shop --set replicaCount=2 --wait
helm list -A
```

Упакуйте свой чарт — так его публикуют в реестр (например, в реестр GitLab из ЛР 3: `helm push`):

```bash
helm package catalog && ls *.tgz
```

!!! success "Проверка задания 4"
    `helm history shop -n shop` показывает 3 ревизии (install, upgrade, rollback); `helm test shop` — `Phase: Succeeded`.

---

## Задание 5. Istio: canary, отказы, mTLS

Istio — сеть сервисов (service mesh): рядом с каждым подом работает прокси Envoy (sidecar), через который проходит весь трафик. Маршрутизацией, повторами, таймаутами, шифрованием и метриками управляют ресурсы Kubernetes, а не код приложения.

### 5.1. Установка

```bash
istioctl install --set profile=demo -y                   # 2-3 минуты
kubectl -n istio-system get pods
kubectl create namespace catalog-mesh
kubectl label namespace catalog-mesh istio-injection=enabled
```

### 5.2. Две версии и маршрутизация

```bash
cd ~/advanced/lab5/istio
kubectl -n catalog-mesh apply -f catalog-v1-v2.yaml -f gateway.yaml -f destinationrule.yaml -f vs-canary.yaml
kubectl -n catalog-mesh get pods                          # READY 2/2: приложение + istio-proxy
kubectl -n catalog-mesh get pod -l version=v1 -o jsonpath='{.items[0].spec.initContainers[*].name}{"\n"}'
# istio-init istio-proxy: в Istio 1.2x прокси работает как «родной» sidecar Kubernetes — init-контейнер с restartPolicy: Always
cat vs-canary.yaml
kubectl -n istio-system port-forward svc/istio-ingressgateway 18080:80 &
for i in $(seq 20); do curl -s localhost:18080/health | jq -r .version; done | sort | uniq -c
curl -s -H "x-canary: true" localhost:18080/health | jq -r .version
```

Около 80 % ответов — версия 1.0, 20 % — 2.0; запросы с заголовком `x-canary: true` всегда идут в v2. Чтобы открыть приложение в браузере на сервере, зайдите на `http://192.168.56.10:18080/`, запустив проброс с адресом `0.0.0.0`: `kubectl -n istio-system port-forward --address 0.0.0.0 svc/istio-ingressgateway 18080:80`.

Переключите 100 % трафика на v2: измените веса в `vs-canary.yaml` (`0` и `100`) и примените — так завершается canary-выпуск.

### 5.3. Отказы и устойчивость

```bash
cat vs-fault.yaml
kubectl -n catalog-mesh apply -f vs-fault.yaml
sleep 10                                   # istiod раздаёт новую конфигурацию прокси несколько секунд
for i in $(seq 20); do curl -s -o /dev/null -w "%{http_code} %{time_total}\n" localhost:18080/health; done
```

Около половины запросов отвечает на 2 с позже, примерно каждый десятый получает `503`. Обратите внимание: `timeout: 1s` и `retries` из того же VirtualService задержку не обрывают и отказы не скрывают (`504` нет). Envoy вносит отказ раньше, чем маршрутизатор начинает отсчёт таймаута и повторов, поэтому устойчивость проверяют на вызывающем сервисе, а не на этом же маршруте. Так проверяют, как система ведёт себя при отказах зависимостей. Верните маршрутизацию: `kubectl -n catalog-mesh apply -f vs-canary.yaml`.

### 5.4. mTLS и наблюдаемость

```bash
kubectl -n catalog-mesh apply -f peerauthentication.yaml
kubectl -n catalog run nomesh --rm -it --restart=Never --image=busybox:1.37 -- wget -T 3 -qO- http://catalog.catalog-mesh/health
# под без sidecar получает отказ: в пространстве catalog-mesh принимается только трафик mTLS
istioctl -n catalog-mesh x describe pod $(kubectl -n catalog-mesh get pod -l version=v1 -o name | head -1 | cut -d/ -f2)
```

Дополнения Istio — Prometheus, Grafana и Kiali (граф сервисов):

```bash
kubectl apply -f /opt/istio/samples/addons/prometheus.yaml -f /opt/istio/samples/addons/kiali.yaml
kubectl -n istio-system rollout status deploy/kiali
for i in $(seq 100); do curl -s -o /dev/null localhost:18080/; done
istioctl dashboard kiali --address 0.0.0.0 --port 20001 &   # браузер: http://192.168.56.10:20001
```

!!! success "Проверка задания 5"
    Распределение ответов близко к 80/20; с заголовком `x-canary` приходит версия 2.0; запрос из пода без sidecar после `PeerAuthentication STRICT` отклоняется.

---

## Задание 6. Очистка

```bash
kill %1 %2 2>/dev/null
minikube stop -p adv                 # кластер сохраняется; удалить: minikube delete -p adv
kubectl --context kubernetes-admin@lab delete deployment web
```

Кластер kubeadm на узлах можно оставить для дополнительных заданий. Разобрать его: `sudo kubeadm reset -f` на каждом узле.

## Дополнительные задания

1. Разверните «Каталог» в кластер kubeadm через Helm. Образ нужно взять из реестра GitLab (ЛР 3): создайте секрет `kubectl create secret docker-registry` и настройте containerd на узлах доверять `192.168.56.10:5050` по HTTP (`/etc/containerd/certs.d/192.168.56.10:5050/hosts.toml`).
2. Обновите кластер kubeadm до следующей минорной версии по процедуре `kubeadm upgrade plan/apply` (сначала control plane, затем рабочий узел с `kubectl drain`).
3. Помощник Helm: перенесите Kustomize-overlays в чарт (`values-dev.yaml`, `values-prod.yaml`) и сравните подходы. Когда удобнее Kustomize, когда Helm?
4. GitOps: установите Argo CD в Minikube и настройте синхронизацию overlay prod из Git-репозитория в GitLab.
5. Istio ambient mode: `istioctl install --set profile=ambient`, пространство с меткой `istio.io/dataplane-mode=ambient` — сеть сервисов без sidecar.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `kubeadm init`: `[ERROR CRI]` / `container runtime is not running` | Не выполнен `prepare.yml` или containerd без CRI: `sudo systemctl status containerd`, повторите плейбук |
| Узлы `NotReady`, coredns в `Pending` | Не установлен CNI (Flannel) или `podSubnet` не совпадает с `10.244.0.0/16` |
| `kubeadm join`: `token ... expired` | Токен живёт 24 ч: `sudo kubeadm token create --print-join-command` на node1 |
| kubectl на workstation: `x509: certificate is valid for ... not node1` | В kubeconfig адрес, которого нет в сертификате; используйте `192.168.56.11` или имя `node1` (есть в `/etc/hosts`) |
| Под `ErrImageNeverPull` / `ImagePullBackOff` с `catalog:1.0` | Образ не собран (не загружен) в Minikube нужного профиля: `minikube -p adv image build ...` или `minikube -p adv image load ...`; проверка — `minikube -p adv image ls` |
| `CreateContainerConfigError: ... runAsNonRoot ... non-numeric user` | Образ должен задавать числовой UID (`USER 65534:65534` в Dockerfile приложения) |
| Istio: поды `1/1` вместо `2/2` | Метка `istio-injection=enabled` поставлена после создания подов: `kubectl -n catalog-mesh rollout restart deploy` |
| `istioctl install` долго ждёт / поды `Pending` | Мало ресурсов: Minikube запущен без `--cpus=4 --memory=7g` (`minikube delete -p adv` и заново) |
