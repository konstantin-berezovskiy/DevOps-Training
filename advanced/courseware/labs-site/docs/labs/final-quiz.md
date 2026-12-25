# Итоговый тест: установка в Kubernetes

Приложение проводит итоговое тестирование по курсу: 30 вопросов, в каждом один верный ответ из четырёх. Результаты хранятся в PostgreSQL и выгружаются в PDF. В [итоговой работе](final.md) его установка — этап 8; здесь описана отдельная установка в любой кластер.

```text
 браузер ─► Service quiz (NodePort 30082) ─► под quiz (Flask) ─► Service quiz-db ─► под quiz-db-0 (PostgreSQL) ─► том 1 ГБ
```

| Возможность | Как работает |
|---|---|
| Вопросы | 8 тем курса; порядок вопросов и вариантов у каждого слушателя свой |
| Сохранение | каждый ответ сразу пишется в базу: закрытая страница или перезапуск пода не теряют работу |
| Время | 45 минут, затем тест завершается сам |
| PDF слушателя | балл, зачёт, результат по темам, его ответы с отметкой «верно / неверно» |
| Страница преподавателя `/admin` | все попытки, PDF с правильными ответами и пояснениями, таблица CSV |

## Что понадобится

- кластер Kubernetes с классом хранилища по умолчанию: `kubectl get storageclass` показывает `(default)`;
- `kubectl` и `kustomize`, Docker для сборки образа;
- файлы приложения: `~/course/advanced/labs/final/quiz`.

```bash
mkdir -p ~/final && cp -r ~/course/advanced/labs/final/quiz ~/final/ 2>/dev/null; cd ~/final/quiz
kubectl get nodes && kubectl get storageclass
```

!!! tip "Кластер из итоговой работы"
    Сначала загрузите переменные: `source ~/final/env.sh`.

## Шаг 1. Собрать образ

```bash
docker build -t quiz:1.0 .
```

!!! success "Проверка"
    `docker images quiz` показывает образ `quiz:1.0`.

Тесты приложения (по желанию): они запускаются рядом с временной базой.

```bash
docker network create quiz-test
docker run -d --rm --name quiz-test-db --network quiz-test -e POSTGRES_USER=quiz -e POSTGRES_PASSWORD=quiz postgres:17-alpine
docker build --target test -t quiz:test . && docker run --rm --network quiz-test -e DATABASE_URL=postgresql://quiz:quiz@quiz-test-db:5432/quiz quiz:test
docker stop quiz-test-db && docker network rm quiz-test
```

## Шаг 2. Передать образ в кластер

=== "Реестр GitLab"

    ```bash
    docker tag quiz:1.0 $REG/quiz:1.0 && docker push $REG/quiz:1.0
    (cd k8s && kustomize edit set image quiz=$REG/quiz:1.0)
    ```

=== "Без реестра (узлы kubeadm)"

    ```bash
    for n in node1 node2; do docker save quiz:1.0 | ssh $n sudo ctr -n k8s.io images import -; done
    ```

=== "Minikube"

    ```bash
    minikube image load quiz:1.0
    ```

## Шаг 3. Создать секреты

Пароли не хранятся в файлах, их задают при установке:

```bash
kubectl create namespace quiz
read -rsp 'Пароль преподавателя: ' TP; echo
kubectl -n quiz create secret generic quiz-secrets \
  --from-literal=db-password="$(openssl rand -hex 12)" --from-literal=admin-password="$TP"; unset TP
```

Только для закрытого реестра — доступ на чтение (токен развёртывания из GitLab с правом `read_registry`):

```bash
kubectl -n quiz create secret docker-registry quiz-registry \
  --docker-server=$IP:5050 --docker-username="$DEPLOY_USER" --docker-password="$DEPLOY_PASSWORD"
```

## Шаг 4. Настроить и установить

Параметры — в `k8s/kustomization.yaml`:

| Параметр | По умолчанию | Значение |
|---|---|---|
| `TIME_LIMIT_MIN` | 45 | время на тест, минут |
| `PASS_PERCENT` | 70 | проходной балл, % |
| `SHOW_ANSWERS` | 0 | `1` — показывать слушателю правильные ответы после теста |

```bash
kubectl apply -k k8s
kubectl -n quiz rollout status statefulset/quiz-db --timeout=180s
kubectl -n quiz rollout status deployment/quiz --timeout=180s
kubectl -n quiz get pods,svc,pvc
```

!!! success "Проверка"
    Поды `quiz-...` и `quiz-db-0` в состоянии `Running`, `READY 1/1`, том `Bound`.

## Шаг 5. Открыть тест

| Кластер | Адрес |
|---|---|
| Итоговая работа | `http://<адрес рабочей VM>:8002` через шлюз |
| Любой кластер | `http://<адрес узла>:30082` |
| Minikube | `minikube service quiz -n quiz --url` |

```bash
curl -s http://node1:30082/ready; echo          # {"status":"ready"}
```

## Как проходит тестирование

**Слушатель** вводит фамилию, имя и группу, отвечает на вопросы, нажимает **Завершить тест** и **Скачать PDF**. Если страница закрылась, её можно открыть снова по тому же адресу `/attempt/...`.

**Преподаватель** открывает `/admin`, пользователь `teacher`, пароль из шага 3. Там же PDF с правильными ответами и кнопка **CSV** для Excel.

!!! warning "Честность теста"
    Правильных ответов нет ни на странице, ни в PDF слушателя, файл с вопросами в образе сжат. Но у того, кто сам установил тест, есть права администратора кластера и пароль преподавателя, поэтому при желании он ответы найдёт. Для зачёта установите тест на стенде преподавателя и дайте слушателям только адрес.

## Обслуживание

```bash
kubectl -n quiz logs deploy/quiz --tail=50                                               # журнал
kubectl -n quiz exec quiz-db-0 -- pg_dump -U quiz quiz > quiz-$(date +%F).sql            # копия результатов
kubectl -n quiz exec -it quiz-db-0 -- psql -U quiz -c 'select name, score from attempts'
```

После изменения параметров снова выполните `kubectl apply -k k8s`: под перезапустится сам. Новый пароль преподавателя:

```bash
kubectl -n quiz patch secret quiz-secrets -p "{\"stringData\":{\"admin-password\":\"НОВЫЙ_ПАРОЛЬ\"}}"
kubectl -n quiz rollout restart deployment/quiz
```

Удаление **вместе со всеми результатами**: `kubectl delete namespace quiz`.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `CreateContainerConfigError` | Не создан секрет `quiz-secrets` (шаг 3) |
| `ImagePullBackOff` | Образ не передан на узел (шаг 2) или нет секрета `quiz-registry` |
| `quiz-db-0` в `Pending` | Нет класса хранилища по умолчанию: `kubectl get storageclass` |
| Под `quiz` перезапускается, в журнале `password authentication failed` | Секрет пересоздан после установки, а в базе старый пароль. Если результаты не нужны, удалите пространство имён и установите заново |
| `/admin` не принимает пароль | Пользователь — `teacher`; пароль сменится только после перезапуска пода |
