# ЛР 1. Создание и управление контейнерами с помощью Docker

**Время:** 5 академических часов · **Стенд:** `workstation` · **Модуль:** 1. Введение в Docker

## Цели

После выполнения работы вы сможете:

- запускать, наблюдать, останавливать и удалять контейнеры;
- написать Dockerfile, собрать образ и объяснить, как работает кэш слоёв;
- связать контейнеры через пользовательскую сеть и сохранить данные в томе;
- собрать многоэтапный образ .NET-приложения eShopOnWeb и запустить его через Docker Compose;
- опубликовать образ в реестре и запустить контейнер из реестра.

## Задания

| № | Задание | Время |
|---|---|---|
| 0 | Подготовка | 10 мин |
| 1 | Управление контейнерами | 40 мин |
| 2 | Dockerfile: образ веб-приложения | 45 мин |
| 3 | Сети и тома | 40 мин |
| 4 | eShopOnWeb: многоэтапная сборка и Compose | 60 мин |
| 5 | Публикация образа в реестре | 30 мин |
| 6 | Очистка и самопроверка | 10 мин |

---

## Задание 0. Подготовка

1. Подключитесь к `workstation` (см. [Стенд и подключение](../stand.md)).
2. Проверьте, что Docker работает без `sudo`:

    ```bash
    docker version
    docker info | grep -E "Server Version|Storage Driver|Cgroup"
    ```

3. Создайте рабочую папку:

    ```bash
    mkdir -p ~/labs/lab1 && cd ~/labs/lab1
    ```

!!! success "Проверка"
    `docker version` выводит два раздела — **Client** и **Server**.

---

## Задание 1. Управление контейнерами

### 1.1. Первый контейнер

```bash
docker run hello-world
docker ps          # пусто: контейнер уже завершился
docker ps -a       # контейнер в статусе Exited (0)
```

Прочитайте вывод `hello-world`: в нём описаны шаги, которые выполнил Docker (поиск образа, загрузка из Docker Hub, создание контейнера).

### 1.2. Веб-сервер в фоне

```bash
docker run -d --name web -p 8080:80 nginx:alpine
docker ps
curl -s localhost:8080 | head -5
```

Откройте в браузере `http://<IP workstation>:8080` (стенд в Azure) или `http://localhost:8080` (локальный стенд с пробросом порта).

!!! success "Проверка"
    Страница *Welcome to nginx!* открывается, `docker ps` показывает контейнер `web` со столбцом `PORTS` = `0.0.0.0:8080->80/tcp`.

### 1.3. Наблюдение за контейнером

```bash
docker logs web                     # журнал запросов nginx
docker logs -f --tail 5 web         # следить за журналом, выход — Ctrl+C
docker exec -it web sh              # оболочка внутри контейнера
```

Внутри контейнера выполните и затем выйдите (`exit`):

```sh
ps                 # nginx — процесс с PID 1
hostname           # совпадает с ID контейнера
cat /etc/os-release
```

Посмотрите на тот же процесс со стороны хоста:

```bash
ps -ef | grep "nginx: master"
docker top web
docker inspect -f '{{.State.Pid}} {{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' web
docker stats --no-stream
```

??? question "Вопрос для самопроверки"
    Почему у процесса nginx разные PID внутри контейнера и на хосте?

    **Ответ:** контейнер работает в собственном пространстве имён PID (namespace). Внутри него первый процесс получает PID 1, а на хосте это обычный процесс со своим номером.

### 1.4. Жизненный цикл

```bash
docker stop web && docker ps -a --filter name=web     # Exited
docker start web && docker ps --filter name=web       # Up
docker restart web
docker rm web                                         # ошибка: контейнер запущен
docker rm -f web                                      # остановить и удалить
```

### 1.5. Интерактивный контейнер и PID 1

```bash
docker run -it --rm --name u1 ubuntu:24.04 bash
```

Внутри: `apt-get update && apt-get install -y curl`, затем `exit`. Выполните `docker ps -a` — контейнера `u1` нет (флаг `--rm`), а установленный curl пропал вместе с ним.

Теперь запустите контейнер без терминала:

```bash
docker run -d --name u2 ubuntu:24.04
docker ps -a --filter name=u2
```

!!! question "Почему контейнер u2 сразу в статусе Exited?"
    Главная команда образа — `bash`. Без терминала (`-it`) ей нечего читать, она завершается, а вместе с PID 1 завершается и контейнер.

### 1.6. Ограничение ресурсов и переменные окружения

```bash
docker run -d --name limited --memory 64m --cpus 0.5 -e GREETING=привет nginx:alpine
docker inspect -f '{{.HostConfig.Memory}} {{.HostConfig.NanoCpus}}' limited
docker exec limited sh -c 'echo $GREETING'
docker rm -f limited u2
```

!!! success "Проверка задания 1"
    `docker ps -a` не показывает контейнеров `web`, `u1`, `u2`, `limited`.

---

## Задание 2. Dockerfile: образ веб-приложения

### 2.1. Исходный код

```bash
mkdir -p ~/labs/lab1/app && cd ~/labs/lab1/app
```

Создайте файл `app.py` (например, `nano app.py`) со следующим содержимым:

```python title="app.py"
"""Учебное веб-приложение ЛР 1: показывает имя хоста, цвет и счётчик посещений.
Если задана переменная REDIS_HOST, счётчик хранится в Redis, иначе — в памяти процесса."""
import os
import socket

from flask import Flask

app = Flask(__name__)
COLOR = os.getenv("APP_COLOR", "blue")
VERSION = os.getenv("APP_VERSION", "1.0")
REDIS_HOST = os.getenv("REDIS_HOST")
_local_hits = 0

if REDIS_HOST:
    import redis
    store = redis.Redis(host=REDIS_HOST, port=6379, socket_connect_timeout=2)


def hit() -> str:
    global _local_hits
    if REDIS_HOST:
        try:
            return str(store.incr("hits"))
        except redis.exceptions.ConnectionError:
            return "нет связи с Redis"
    _local_hits += 1
    return str(_local_hits)


@app.route("/")
def index():
    return (
        f"<body style='font-family:sans-serif;background:{COLOR};color:white;padding:2em'>"
        f"<h1>Привет из контейнера!</h1>"
        f"<p>Хост (ID контейнера): <b>{socket.gethostname()}</b></p>"
        f"<p>Версия: <b>{VERSION}</b>, цвет: <b>{COLOR}</b></p>"
        f"<p>Посещений: <b>{hit()}</b></p></body>"
    )


@app.route("/health")
def health():
    return {"status": "ok", "version": VERSION}


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
```

И файл зависимостей:

```bash
printf 'flask==3.1.*\nredis==5.*\n' > requirements.txt
```

### 2.2. Напишите Dockerfile

Создайте в той же папке файл `Dockerfile`, который:

1. берёт базовый образ `python:3.12-slim`;
2. делает рабочим каталогом `/app`;
3. **сначала** копирует `requirements.txt` и устанавливает зависимости (`pip install --no-cache-dir -r requirements.txt`);
4. **затем** копирует `app.py`;
5. задаёт переменные `APP_COLOR=blue` и `APP_VERSION=1.0`;
6. документирует порт 5000;
7. запускает приложение от пользователя `nobody`;
8. командой запуска делает `python app.py`.

Создайте `.dockerignore`:

```bash
printf '__pycache__/\n*.pyc\n.git/\n.venv/\n' > .dockerignore
```

??? tip "Подсказка: эталонный Dockerfile"
    ```dockerfile
    # Эталонное решение задания 2 ЛР 1
    FROM python:3.12-slim
    
    WORKDIR /app
    
    # Зависимости отдельным слоем: при изменении кода не переустанавливаются
    COPY requirements.txt .
    RUN pip install --no-cache-dir -r requirements.txt
    
    COPY app.py .
    
    ENV APP_COLOR=blue \
        APP_VERSION=1.0
    EXPOSE 5000
    
    # Не запускаем приложение от root
    USER nobody
    
    CMD ["python", "app.py"]
    ```

### 2.3. Сборка и запуск

```bash
docker build -t hello:1.0 .
docker images hello
docker run -d --name hello -p 5000:5000 hello:1.0
curl -s localhost:5000/health
```

Откройте `http://<IP workstation>:5000` и обновите страницу несколько раз — растёт счётчик посещений.

!!! success "Проверка"
    `/health` возвращает `{"status":"ok","version":"1.0"}`, страница синего цвета, имя хоста совпадает с ID контейнера из `docker ps`.

### 2.4. Слои и кэш

```bash
docker history hello:1.0
```

Измените в `app.py` текст заголовка (например, «Привет из контейнера, версия 2!») и пересоберите:

```bash
docker build -t hello:1.1 .
```

Обратите внимание: шаг `RUN pip install` помечен `CACHED` и выполнился мгновенно.

??? question "Что будет, если поменять местами COPY app.py и RUN pip install?"
    Любое изменение кода сделает недействительным кэш слоя с `app.py` и всех следующих слоёв, и зависимости будут ставиться при каждой сборке заново. Проверьте это сами, если есть время.

### 2.5. Один образ — разные настройки

```bash
docker run -d --name hello-green -p 5001:5000 -e APP_COLOR=green -e APP_VERSION=1.1 hello:1.1
curl -s localhost:5001 | grep -o "Версия: <b>[^<]*"
```

Убедитесь, что приложение запущено не от root:

```bash
docker exec hello id
```

!!! success "Проверка задания 2"
    Работают два контейнера (`hello` на 5000, `hello-green` на 5001), `id` показывает `uid=65534(nobody)`.

---

## Задание 3. Сети и тома

### 3.1. Сеть по умолчанию и пользовательская сеть

Счётчик сейчас хранится в памяти каждого контейнера отдельно. Вынесем его в Redis.

```bash
docker network create appnet
docker volume create redis-data
docker run -d --name redis --network appnet \
  -v redis-data:/data redis:7-alpine redis-server --appendonly yes
```

Запустите два экземпляра приложения в той же сети:

```bash
docker rm -f hello hello-green
for i in 1 2; do
  docker run -d --name app$i --network appnet -p 500$i:5000 \
    -e REDIS_HOST=redis -e APP_COLOR=$([ $i = 1 ] && echo blue || echo purple) hello:1.1
done
for i in 1 2 1 2; do curl -s localhost:500$i | grep -o "Посещений: <b>[^<]*"; done
```

!!! success "Проверка"
    Счётчик общий и растёт сквозь оба экземпляра: 1, 2, 3, 4. Контейнеры обращаются к Redis по имени `redis` — работает встроенный DNS пользовательской сети.

Убедитесь, что в сети по умолчанию имена не разрешаются:

```bash
docker run --rm busybox nslookup redis            # ошибка
docker run --rm --network appnet busybox nslookup redis   # адрес найден
docker network inspect appnet -f '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{"\n"}}{{end}}'
```

### 3.2. Данные переживают контейнер

```bash
curl -s localhost:5001 | grep -o "Посещений: <b>[^<]*"     # запомните значение
docker rm -f redis
docker run -d --name redis --network appnet \
  -v redis-data:/data redis:7-alpine redis-server --appendonly yes
sleep 2; curl -s localhost:5001 | grep -o "Посещений: <b>[^<]*"
docker volume inspect redis-data
```

!!! success "Проверка"
    После пересоздания контейнера Redis счётчик продолжился с прежнего значения, а не начался с 1.

### 3.3. Bind mount

```bash
mkdir -p ~/labs/lab1/site && echo "<h1>Страница с хоста</h1>" > ~/labs/lab1/site/index.html
docker run -d --name static -p 8081:80 -v ~/labs/lab1/site:/usr/share/nginx/html:ro nginx:alpine
curl -s localhost:8081
echo "<p>Изменено на хосте</p>" >> ~/labs/lab1/site/index.html && curl -s localhost:8081
docker rm -f static app1 app2 redis
```

---

## Задание 4. eShopOnWeb: многоэтапная сборка и Compose

### 4.1. Получение исходного кода

```bash
cd ~/labs/lab1
git clone --depth 1 https://github.com/MicrosoftLearning/EshopOnWebDN11.git eshop
cd eshop
cat src/Web/Dockerfile
```

Найдите в Dockerfile два этапа (`AS build` и `AS runtime`) и ответьте себе: какие файлы попадают в итоговый образ?

### 4.2. Сборка образа витрины

!!! info "Сборка занимает 5–7 минут"
    Образ .NET SDK весит около 1 ГБ (стенд старается загрузить его заранее, но при сбое сети он скачается во время сборки), а `dotnet restore` скачивает пакеты NuGet. Пока идёт сборка, переходите к чтению шага 4.3.

```bash
docker build -t eshopweb:1.0 -f src/Web/Dockerfile .
```

Сравните размеры:

```bash
docker images | grep -E "eshopweb|dotnet/sdk|dotnet/aspnet"
```

!!! success "Проверка"
    Образ `eshopweb:1.0` в несколько раз меньше образа `mcr.microsoft.com/dotnet/sdk:11.0`: компилятор и исходники остались в этапе сборки.

### 4.3. Запуск витрины

```bash
docker run -d --name eshop -p 5106:8080 \
  -e UseOnlyInMemoryDatabase=true -e ASPNETCORE_ENVIRONMENT=Development eshopweb:1.0
docker logs -f eshop      # дождитесь "Now listening on: http://[::]:8080", затем Ctrl+C
```

Откройте `http://<IP workstation>:5106` — каталог магазина. Добавьте товар в корзину.

### 4.4. Docker Compose: витрина и API

Создайте в корне репозитория файл `compose.lab.yaml`:

```yaml title="compose.lab.yaml"
# Docker Compose для eShopOnWeb (ЛР 1, задание 4).
# Скопируйте в корень клонированного репозитория EshopOnWebDN11 под именем compose.lab.yaml и запустите:
#   docker compose -f compose.lab.yaml up -d --build
name: eshop

services:
  web:
    image: eshopweb:1.0
    build:
      context: .
      dockerfile: src/Web/Dockerfile
    ports:
      - "5106:8080"
    environment:
      - UseOnlyInMemoryDatabase=true
      - ASPNETCORE_ENVIRONMENT=Development
    restart: unless-stopped

  api:
    image: eshoppublicapi:1.0
    build:
      context: .
      dockerfile: src/PublicApi/Dockerfile
    ports:
      - "5200:8080"
    environment:
      - UseOnlyInMemoryDatabase=true
      - ASPNETCORE_ENVIRONMENT=Development
    restart: unless-stopped
```

```bash
docker rm -f eshop
docker compose -f compose.lab.yaml up -d --build
docker compose -f compose.lab.yaml ps
docker compose -f compose.lab.yaml logs --tail 20 api
```

Откройте:

- `http://<IP workstation>:5106` — витрина;
- `http://<IP workstation>:5200/swagger` — документация Public API.

Проверьте, что сервисы видят друг друга по имени:

```bash
docker compose -f compose.lab.yaml exec web getent hosts api
docker network ls | grep eshop
```

!!! success "Проверка задания 4"
    `docker compose ps` показывает сервисы `web` и `api` в состоянии *running*, витрина и Swagger открываются.

---

## Задание 5. Публикация образа в реестре

Выберите реестр:

=== "Docker Hub"

    Нужна бесплатная учётная запись на [hub.docker.com](https://hub.docker.com).

    ```bash
    docker login -u <логин>
    docker tag hello:1.1 <логин>/hello:1.1
    docker push <логин>/hello:1.1
    ```

    Обратите внимание: при повторном `docker push` слои отмечены *Layer already exists*.

    ```bash
    export IMG=<логин>/hello:1.1
    ```

=== "Azure Container Registry (стенд в Azure)"

    Рабочая VM имеет доступ к вашей группе ресурсов `$LAB_RESOURCE_GROUP` через управляемое удостоверение.

    ```bash
    az login --identity
    ACR=acr$(whoami)$RANDOM
    az acr create -g $LAB_RESOURCE_GROUP -n $ACR --sku Basic -o table
    az acr login -n $ACR
    docker tag hello:1.1 $ACR.azurecr.io/hello:1.1
    docker push $ACR.azurecr.io/hello:1.1
    az acr repository list -n $ACR -o table
    export IMG=$ACR.azurecr.io/hello:1.1
    ```

    Запишите имя реестра `$ACR` — он понадобится в итоговой работе.

Удалите локальную копию и запустите контейнер из реестра:

```bash
docker rmi hello:1.1 $IMG
docker run -d --name from-registry -p 5000:5000 $IMG     # образ скачивается
curl -s localhost:5000/health
```

!!! success "Проверка задания 5"
    Образ виден в реестре (веб-интерфейс Docker Hub или `az acr repository list`), контейнер `from-registry` запущен из скачанного образа.

---

## Задание 6. Очистка и самопроверка

```bash
docker rm -f from-registry
docker compose -f ~/labs/lab1/eshop/compose.lab.yaml down
docker network rm appnet
docker system df
```

!!! warning "Не удаляйте образы eshopweb и eshoppublicapi"
    Они понадобятся в ЛР 2 (Kubernetes). Том `redis-data` можно удалить: `docker volume rm redis-data`.

### Контрольный список

- [ ] Могу объяснить разницу между образом и контейнером
- [ ] Умею запускать контейнер в фоне с портом, именем и переменными окружения
- [ ] Умею смотреть журнал и заходить внутрь контейнера
- [ ] Написал Dockerfile и понимаю, почему зависимости копируются раньше кода
- [ ] Связал контейнеры через пользовательскую сеть, сохранил данные в томе
- [ ] Собрал многоэтапный образ eShopOnWeb и запустил его через Compose
- [ ] Опубликовал образ в реестре и запустил контейнер из реестра

## Дополнительные задания

1. Добавьте в Dockerfile приложения `HEALTHCHECK`, использующий `/health`, и посмотрите статус в `docker ps`.
2. Соберите образ `eshoppublicapi` с тегом по короткому хешу коммита: `-t eshoppublicapi:$(git rev-parse --short HEAD)`.
3. Добавьте в `compose.lab.yaml` сервис SQL Server (`mcr.microsoft.com/mssql/server:2022-latest`) с томом и переключите приложения на него (`UseOnlyInMemoryDatabase=false`, строки подключения через переменные окружения `ConnectionStrings__CatalogConnection` и `ConnectionStrings__IdentityConnection`).
4. Просканируйте образ на уязвимости: `docker scout cves hello:1.1` (нужен вход в Docker Hub) или `trivy image hello:1.1`.

## Типичные ошибки

| Симптом | Причина и решение |
|---|---|
| `permission denied ... docker.sock` | Пользователь не в группе `docker` или не перелогинился |
| `Bind for 0.0.0.0:8080 failed: port is already allocated` | Порт занят другим контейнером: `docker ps`, удалите его или выберите другой порт |
| `Conflict. The container name "/web" is already in use` | Контейнер с таким именем уже есть (возможно, остановленный): `docker rm -f web` |
| Страница не открывается из браузера | Не опубликован порт (`-p`), или порт закрыт в NSG/файрволе стенда — используйте 80, 8080, 5106, 5200 |
| `toomanyrequests` при загрузке образа | Лимит анонимных загрузок Docker Hub: выполните `docker login` |
| Сборка eShop падает на `dotnet restore` | Нет доступа к `api.nuget.org`: проверьте `curl -I https://api.nuget.org/v3/index.json` |
